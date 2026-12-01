# Bundled models (NOTICE)

Both models are licensed under the Apache License 2.0.

- EfficientDet-Lite0 (int8) object detector, from Google MediaPipe Models:
  https://storage.googleapis.com/mediapipe-models/object_detector/efficientdet_lite0/int8/1/efficientdet_lite0.tflite
  `coco_labels.txt` is the label map embedded in that model's metadata
  (90 COCO category slots; 10 unused slots are "???", leaving 80 labels).
- YAMNet audio classifier (float32), from Google MediaPipe Models:
  https://storage.googleapis.com/mediapipe-models/audio_classifier/yamnet/float32/1/yamnet.tflite
  `yamnet_labels.txt` is the display_name column of
  https://raw.githubusercontent.com/tensorflow/models/master/research/audioset/yamnet/yamnet_class_map.csv
  (521 AudioSet classes, Apache-2.0, TensorFlow Models authors).

Licence text: https://www.apache.org/licenses/LICENSE-2.0
