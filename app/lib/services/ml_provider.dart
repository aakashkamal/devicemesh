import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ml/models.dart';

/// Loaded detection/sound interpreters shared by worker and coordinator.
final mlServiceProvider = Provider<MlService>((ref) => MlService());
