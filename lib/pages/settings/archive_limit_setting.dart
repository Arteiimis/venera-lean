import 'package:material_ui/material_ui.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/utils/archive_security.dart';
import 'package:venera/utils/translations.dart';

/// Extraction budget for downloaded and imported archives.
///
/// Device-specific on purpose: it protects this device's free space, so a
/// larger value chosen on a desktop must not follow the user to a phone.
class ArchiveLimitSetting extends StatelessWidget {
  const ArchiveLimitSetting({super.key});

  static const _presets = <int>[
    256,
    512,
    1024,
    2048,
    4096,
    8192,
    16384,
    32768,
    65536,
  ];

  static const _customValue = -1;

  String _format(int mb) => mb % 1024 == 0 ? '${mb ~/ 1024} GB' : '$mb MB';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appdata.settings,
      builder: (context, _) {
        final stored = appdata.settings[ArchiveLimits.expandedLimitSettingKey];
        final current = stored is int
            ? stored.clamp(
                ArchiveLimits.minExpandedLimitMB,
                ArchiveLimits.maxExpandedLimitMB,
              )
            : ArchiveLimits.defaultExpandedLimitMB;
        final values = {..._presets, current}.toList()..sort();
        return ListTile(
          title: Text('Extraction size limit'.tl),
          subtitle: Text(
            'Downloads that expand beyond this limit stop and wait for a single approval. Other safety limits still apply.'
                .tl,
          ),
          trailing: DropdownButton<int>(
            value: current,
            items: [
              for (final mb in values)
                DropdownMenuItem(value: mb, child: Text(_format(mb))),
              DropdownMenuItem(value: _customValue, child: Text('Custom…'.tl)),
            ],
            onChanged: (value) {
              if (value == null) return;
              if (value == _customValue) {
                showInputDialog(
                  context: context,
                  title: 'Set extraction size limit'.tl,
                  hintText: 'Size in MB'.tl,
                  initialValue: '$current',
                  inputValidator: RegExp(r'^\d+$'),
                  onConfirm: (text) {
                    final mb = int.parse(text);
                    if (mb < ArchiveLimits.minExpandedLimitMB ||
                        mb > ArchiveLimits.maxExpandedLimitMB) {
                      return 'Between @min and @max MB'.tlParams({
                        'min': ArchiveLimits.minExpandedLimitMB,
                        'max': ArchiveLimits.maxExpandedLimitMB,
                      });
                    }
                    appdata.settings[ArchiveLimits.expandedLimitSettingKey] =
                        mb;
                    appdata.saveData();
                    return null;
                  },
                );
                return;
              }
              appdata.settings[ArchiveLimits.expandedLimitSettingKey] = value;
              appdata.saveData();
            },
          ),
        );
      },
    );
  }
}
