import 'package:devicemesh/services/coordinator_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('prefers wifi/hotspot over mobile data and vpn', () {
    expect(
        pickLanAddress([('rmnet_data0', '10.1.2.3'), ('tun0', '10.8.0.2'), ('wlan0', '192.168.1.7')]),
        '192.168.1.7');
    expect(pickLanAddress([('rmnet0', '10.1.2.3'), ('swlan0', '192.168.43.1')]), '192.168.43.1');
    expect(pickLanAddress([('ap0', '192.168.49.1')]), '192.168.49.1');
    expect(pickLanAddress([('rmnet0', '10.1.2.3')]), isNull);
  });
}
