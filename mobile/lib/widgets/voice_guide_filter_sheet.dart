import 'package:material_ui/material_ui.dart';
import '../models/call_models.dart';

Future<void> showVoiceGuideFilterSheet(
  BuildContext context, {
  required Map<VoiceAnnouncementCategory, bool> initialFilters,
  required bool masterTtsEnabled,
  required ValueChanged<Map<VoiceAnnouncementCategory, bool>> onChanged,
}) {
  final current = <VoiceAnnouncementCategory, bool>{
    for (final category in VoiceAnnouncementCategory.values)
      category: initialFilters[category] ?? true,
  };

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF161B22),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          void applyPreset(Map<VoiceAnnouncementCategory, bool> next) {
            setSheetState(() {
              current
                ..clear()
                ..addAll(next);
            });
            onChanged(Map<VoiceAnnouncementCategory, bool>.from(current));
          }

          final enabledCount = VoiceAnnouncementCategory.values
              .where((c) => current[c] ?? true)
              .length;

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.82,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.tune_rounded,
                          color: Color(0xFFFF9800),
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            '音声ガイドのカスタマイズ',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '$enabledCount/${VoiceAnnouncementCategory.values.length} ON',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFFF9800),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                    const Text(
                      '必要なアナウンスだけをオンにできます（変更は即保存・反映されます）',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Color(0xFF9EA7B3),
                      ),
                    ),
                    if (!masterTtsEnabled) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2B1F0A),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFFFF9800).withValues(alpha: 0.6),
                          ),
                        ),
                        child: const Text(
                          '現在「音声アナウンス（TTS）」全体がOFFです。項目設定は保存され、TTSをONにすると適用されます。',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFFFFCC80),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton(
                          onPressed: () => applyPreset(defaultVoiceGuideFilters()),
                          child: const Text('すべてON'),
                        ),
                        OutlinedButton(
                          onPressed: () => applyPreset({
                            for (final c in VoiceAnnouncementCategory.values)
                              c: c.isEssentialPreset,
                          }),
                          child: const Text('重要のみ（圏外・退出）'),
                        ),
                        OutlinedButton(
                          onPressed: () => applyPreset({
                            for (final c in VoiceAnnouncementCategory.values)
                              c: false,
                          }),
                          child: const Text('すべてOFF'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Divider(color: Color(0xFF30363D), height: 1),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: VoiceAnnouncementCategory.values.length,
                        separatorBuilder: (_, _) => const Divider(
                          color: Color(0xFF21262D),
                          height: 1,
                        ),
                        itemBuilder: (_, index) {
                          final category =
                              VoiceAnnouncementCategory.values[index];
                          final value = current[category] ?? true;
                          return SwitchListTile.adaptive(
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            title: Text(
                              category.label,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14.5,
                              ),
                            ),
                            subtitle: Text(
                              category.example,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF9EA7B3),
                              ),
                            ),
                            value: value,
                            onChanged: (next) {
                              setSheetState(() {
                                current[category] = next;
                              });
                              onChanged(
                                Map<VoiceAnnouncementCategory, bool>.from(
                                  current,
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
