"""Build local SigLIP 2 text vectors. No user photos or food logs are used.

Run python scripts/build_dish_vectors.py from the app root with the three
pinned files in build/dish (see NOTICE-siglip2.txt). Tested with numpy,
onnxruntime 1.22.0 and tokenizers 0.21.4. Only vision weights ship.
"""
from pathlib import Path
import gzip
import hashlib
import shutil
import sqlite3
import numpy as np
import onnxruntime as ort
from tokenizers import Tokenizer

assets = Path("android/app/src/main/assets/food")
source = Path("build/dish")
inputs = {
    "vision_model_q4.onnx": "03e61be280fb24114facd87a1e1e6b2b654aad49845686da2f930c72740914aa",
    "text_model_int8.onnx": "3a0603d3a00c05a80a6ded4743c16aaac7b1e62cdcc7e362e7ce418659b96400",
    "tokenizer.json": "cb9140fae3ac5122c972d37adf83e1248471a38147ad76f8215c8872c6fd8322",
}
for file, expected in inputs.items():
    if hashlib.sha256((source / file).read_bytes()).hexdigest() != expected:
        raise ValueError(f"Wrong revision: {file}")

# Search terms use the same whitespace/underscore removal as MfdsFoodCatalog.
with gzip.open("assets/data/mfds_foods.sqlite.gz") as stream:
    with (source / "catalog.sqlite").open("wb") as db_file:
        shutil.copyfileobj(stream, db_file)
db = sqlite3.connect((source / "catalog.sqlite").resolve().as_uri() + "?mode=ro", uri=True)
keys = {r[0] for r in db.execute("SELECT search_name FROM catalog_foods WHERE kcal >= 0 AND basis > 0")}
db.close()
labels = (assets / "dishes.txt").read_bytes()
rows = labels.decode().splitlines()
prompts = []
seen = set()
for line in rows:
    name, english, *alt = line.split("|")
    query = (alt[0] if alt else name).replace(" ", "").replace("_", "")
    if not query or not (query in keys or any(query in k for k in keys)):
        raise ValueError(f"No catalog match: {name}")
    if query in seen:
        raise ValueError(f"Duplicate query: {query}")
    seen.add(query)
    prompts.extend([f"a photo of {english}.", f"{name} 사진"])
print(len(rows), "distinct catalog matches", flush=True)

# Include non-food references so the nearest dish is not always shown.
backgrounds = [
    "an empty table", "a wall", "a black screen", "a blank white surface",
    "a hand", "a person's face", "a cat or dog", "a room with furniture",
    "a computer keyboard", "a computer monitor displaying text", "a smartphone",
    "an empty bowl or plate", "an empty cup", "a spoon and fork", "a piece of fabric",
    "a printed document", "a nutrition facts label", "a sealed package with writing",
    "a plastic water bottle", "a kitchen", "a street", "a blurry photo of nothing",
    "a tree or plant", "a book", "a workout gym", "a floor", "a desk",
]
prompts.extend("a photo of " + bg + "." for bg in backgrounds)
tok = Tokenizer.from_file(str(source / "tokenizer.json"))
tok.enable_padding(length=64, pad_id=0, pad_token="<pad>")
opts = ort.SessionOptions()
opts.intra_op_num_threads = 6
model = ort.InferenceSession(str(source / "text_model_int8.onnx"), opts)
vectors = []
for i in range(0, len(prompts), 8):
    ids = np.array([x.ids for x in tok.encode_batch(prompts[i:i+8])], dtype=np.int64)
    assert ids.shape[1] == 64 and (ids[:, -1] == 0).all()
    vectors.extend(model.run(["pooler_output"], {"input_ids": ids})[0])

def normalized(x):
    return x / np.linalg.norm(x, axis=-1, keepdims=True)

v = normalized(np.stack(vectors))
food = normalized(v[:len(rows)*2].reshape(-1, 2, 768).mean(axis=1))
out = np.vstack([food, v[len(rows)*2:]])
assert np.isfinite(out).all() and out.shape == (len(rows)+len(backgrounds), 768)
# Hash canonical label order to avoid applying the wrong vectors after edits.
canonical = "\n".join(rows).encode()
(assets / "dishes.bin").write_bytes(hashlib.sha256(canonical).digest() + out.astype("<f4").tobytes())
shutil.copyfile(source / "vision_model_q4.onnx", assets / "siglip2.onnx")
print("Generated", out.shape)
