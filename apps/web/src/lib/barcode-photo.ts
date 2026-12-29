import {
  BarcodeFormat,
  BinaryBitmap,
  DecodeHintType,
  HTMLCanvasElementLuminanceSource,
  HybridBinarizer,
  MultiFormatReader,
} from '@zxing/library';
import { validBarcode } from './nutrition';

// This module is loaded only when a photo is chosen. No image leaves the browser.
export async function readBarcodePhoto(file: File): Promise<string | undefined> {
  const image = await createImageBitmap(file);
  try {
    const canvas = document.createElement('canvas');
    const context = canvas.getContext('2d', { willReadFrequently: true });
    if (!context) return;
    const scale = Math.min(1, 1920 / Math.max(image.width, image.height));
    const width = Math.max(1, Math.round(image.width * scale));
    const height = Math.max(1, Math.round(image.height * scale));
    const hints = new Map();
    hints.set(DecodeHintType.TRY_HARDER, true);
    hints.set(DecodeHintType.POSSIBLE_FORMATS, [
      BarcodeFormat.EAN_13, BarcodeFormat.EAN_8, BarcodeFormat.UPC_A,
      BarcodeFormat.ITF, BarcodeFormat.CODE_128,
    ]);
    const reader = new MultiFormatReader();
    for (const angle of [0, Math.PI / 2, -0.14, 0.14]) {
      canvas.width = angle === Math.PI / 2 ? height : width;
      canvas.height = angle === Math.PI / 2 ? width : height;
      context.fillStyle = 'white';
      context.fillRect(0, 0, canvas.width, canvas.height);
      context.translate(canvas.width / 2, canvas.height / 2);
      context.rotate(angle);
      context.drawImage(image, -width / 2, -height / 2, width, height);
      const source = new HTMLCanvasElementLuminanceSource(canvas);
      try {
        const code = reader.decode(new BinaryBitmap(new HybridBinarizer(source)), hints).getText();
        if (validBarcode(code)) return code;
      } catch {
        // A vertical or slightly tilted label may decode in the next orientation.
      }
    }
  } finally {
    image.close();
  }
}
