# Bundled models (NOTICE)

Both models are licensed under the Apache License 2.0.

- EfficientDet-Lite0 (int8) object detector, from Google's TF Lite Task Library model zoo:
  https://storage.googleapis.com/download.tensorflow.org/models/tflite/task_library/object_detection/android/lite-model_efficientdet_lite0_detection_metadata_1.tflite (TF Lite Task Library model with built-in detection post-processing; labels from its embedded labelmap.txt)
  `coco_labels.txt` is the label map embedded in that model's metadata
  (90 COCO category slots; 10 unused slots are "???", leaving 80 labels).
- YAMNet audio classifier (float32), from Google MediaPipe Models:
  https://storage.googleapis.com/mediapipe-models/audio_classifier/yamnet/float32/1/yamnet.tflite
  `yamnet_labels.txt` is the display_name column of
  https://raw.githubusercontent.com/tensorflow/models/master/research/audioset/yamnet/yamnet_class_map.csv
  (521 AudioSet classes, Apache-2.0, TensorFlow Models authors).

Licence text: https://www.apache.org/licenses/LICENSE-2.0
