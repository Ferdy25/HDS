import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/focus/data/focus_lock_platform.dart';
import 'package:hds/features/focus/presentation/focus_lock_settings.dart';

void main() {
  test(
    'App search matches label and package without changing selection source',
    () {
      const apps = [
        LockableApp(packageName: 'com.example.video', label: 'Video Player'),
        LockableApp(packageName: 'com.example.chat', label: 'Chat'),
      ];
      expect(filterLockableApps(apps, ' VIDEO '), [apps.first]);
      expect(filterLockableApps(apps, 'example.chat'), [apps.last]);
      expect(filterLockableApps(apps, 'missing'), isEmpty);
      expect(filterLockableApps(apps, ''), apps);
    },
  );
}
