import 'package:extron_configurator/services/ios_share.dart';
import 'package:extron_configurator/services/mac_share.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => MacShare.useForTest(null));

  test('leaves paths alone while the share is not mounted', () {
    MacShare.useForTest(null);
    const p = r'\\doit-files\ATEC\CTS\StaffFiles\x.json';
    expect(MacShare.translate(p), p);
    expect(MacShare.toUnc('/Volumes/ATEC/CTS/x.json'), '/Volumes/ATEC/CTS/x.json');
  });

  test('maps \\\\doit-files\\ATEC paths onto the mount and back', () {
    MacShare.useForTest('/Volumes/ATEC');
    const unc = r'\\doit-files\ATEC\CTS\StaffFiles\Classroom Technology'
        r'\Projects\Configurator_Files\av_devices.json';
    const mac = '/Volumes/ATEC/CTS/StaffFiles/Classroom Technology/Projects/'
        'Configurator_Files/av_devices.json';
    expect(MacShare.translate(unc), mac);
    expect(MacShare.toUnc(mac), unc);
    expect(sharePath(unc), mac);
    expect(uncPath(mac), unc);
    expect(MacShare.translate(r'\\DOIT-FILES.csuchico.edu\atec\CTS\x.csv'),
        '/Volumes/ATEC/CTS/x.csv');
    expect(MacShare.translate(r'\\doit-files\ATEC'), '/Volumes/ATEC');
    expect(MacShare.toUnc('/Volumes/ATEC'), r'\\doit-files\ATEC');
  });

  test('leaves other paths alone', () {
    MacShare.useForTest('/Volumes/ATEC');
    for (final p in [
      'processors.json',
      '/Users/me/file.csv',
      '/Volumes/ATEC-1/file',
      r'\\doit-files\ATECX\file',
      r'\\other\ATEC\file',
      r'C:\data\file.csv',
    ]) {
      expect(MacShare.translate(p), p);
      expect(MacShare.toUnc(p), p);
    }
  });
}
