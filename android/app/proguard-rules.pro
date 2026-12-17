# ONNX Runtime looks up Java classes and members by name via JNI during inference.
-keep class ai.onnxruntime.** { *; }
