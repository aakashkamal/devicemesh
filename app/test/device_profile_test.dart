import 'package:devicemesh/services/device_profile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a join right at launch gets the stored id, never an empty one', () async {
    SharedPreferences.setMockInitialValues({'nodeId': 'abc-123'});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final id = await c.read(deviceProfileProvider.notifier).ensureNodeId();
    expect(id, 'abc-123');
    expect(c.read(deviceProfileProvider).nodeId, 'abc-123');
  });

  test('on a fresh install, callers racing at launch all get the same new id', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final ctl = c.read(deviceProfileProvider.notifier);
    final ids = await Future.wait([ctl.ensureNodeId(), ctl.ensureNodeId(), ctl.ensureNodeId()]);
    expect(ids.first, isNotEmpty);
    expect(ids.toSet(), hasLength(1));
    expect((await SharedPreferences.getInstance()).getString('nodeId'), ids.first);
  });
}
