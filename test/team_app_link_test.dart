import 'package:extron_configurator/team/team_app_launch.dart';
import 'package:flutter_test/flutter_test.dart';

// On an iPhone or iPad another CTS app is reached by its link, not started.
void main() {
  test('a Room Hub request is the dashboard link, action as typed', () {
    // The dashboard's app_links.dart reads the action as typed and only
    // answers 'openRoom' - a Uri would have sent 'openroom'.
    final link = teamAppLink(
        'dashboard', TeamAppRequest.create('openRoom', {'room': 'BSS 110'}));
    expect(link, 'ctsdashboard://openRoom?room=BSS%20110');
  });

  test('no request only opens the app', () {
    expect(teamAppLink('dashboard', null), 'ctsdashboard://open');
  });

  test('Instructor Contact and this app have links too (a Mac)', () {
    expect(teamAppLink('instructor', null), 'instructorcontact://open');
    expect(teamAppLink('configurator', null), 'roomconfigbuilder://open');
  });

  test('an app with no link has none', () {
    expect(teamAppLink('geoguesser', null), isNull);
  });
}
