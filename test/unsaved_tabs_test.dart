import 'package:flutter_test/flutter_test.dart';

import 'package:extron_configurator/app_state.dart';

/// Which pages have unsaved changes: the dots in the side menu, and the
/// control schematic counting toward the room's unsaved state.
void main() {
  AppStateProvider room() {
    final p = AppStateProvider(autoLoadSettings: false)
      ..currentConfigPath = 'C:/rooms/THMA_130_config.json';
    p.roomConfig = {
      'SYSTEM_SETUP': {'gve_bldg': 'THMA', 'gve_room': '130'},
    };
    p.markRoomSaved();
    return p;
  }

  test('a freshly saved room has no unsaved pages', () {
    final p = room();
    expect(p.computeUnsavedRoomTabs(), isEmpty);
    expect(p.roomHasUnsavedChanges, isFalse);
  });

  test('a config edit marks the config pages only', () {
    final p = room();
    p.roomConfig['SYSTEM_SETUP']['gve_room'] = '131';
    p.notifyListeners();
    expect(p.computeUnsavedRoomTabs(),
        {AppTab.wizard, AppTab.devices, AppTab.system, AppTab.rawJson});
  });

  test('a floor plan edit marks Floor Plan', () {
    final p = room();
    p.avThrowDistanceFt = 14;
    p.notifyListeners();
    expect(p.computeUnsavedRoomTabs(), {AppTab.floorPlan});
    expect(p.roomHasUnsavedChanges, isTrue);
  });

  test('a schematic edit marks Schematic and the room; saving clears it', () {
    final p = room();
    p.schematicPositions['PROJECTORDEVICE_1'] = const Offset(40, 80);
    p.notifyListeners();
    expect(p.computeUnsavedRoomTabs(), {AppTab.schematic});
    expect(p.roomHasUnsavedChanges, isTrue);
    p.markRoomSaved();
    expect(p.computeUnsavedRoomTabs(), isEmpty);
    expect(p.roomHasUnsavedChanges, isFalse);
  });

  test('no room open: nothing is marked', () {
    final p = AppStateProvider(autoLoadSettings: false);
    p.schematicPositions['x'] = Offset.zero;
    expect(p.computeUnsavedRoomTabs(), isEmpty);
  });
}
