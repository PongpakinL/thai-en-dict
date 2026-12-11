import 'package:material_ui/material_ui.dart';

import '../models/dictionary_entry.dart';
import '../services/tts_service.dart';
import '../state/dictionary_controller.dart';

class MeaningScreen extends StatefulWidget {
  const MeaningScreen({
    super.key,
    required this.entry,
    required this.controller,
  });

  final DictionaryEntry entry;
  final DictionaryController controller;

  @override
  State<MeaningScreen> createState() => _MeaningScreenState();
}

class _MeaningScreenState extends State<MeaningScreen> {
  @override
  void dispose() {
    widget.controller.stopSpeaking();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entry = widget.entry;
    final isEnglish = entry.lang == DictionaryLang.en;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEnglish ? 'English → Thai' : 'Thai → English'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            _HeaderCard(
              entry: entry,
              onSpeakUs: isEnglish
                  ? () => widget.controller
                      .speakEnglish(entry.word, accent: TtsAccent.us)
                  : null,
              onSpeakUk: isEnglish
                  ? () => widget.controller
                      .speakEnglish(entry.word, accent: TtsAccent.uk)
                  : null,
            ),
            const SizedBox(height: 16),
            if (entry.posGroups.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'No definitions available for this entry.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              )
            else
              for (int i = 0; i < entry.posGroups.length; i++) ...[
                _PosGroupCard(
                  group: entry.posGroups[i],
                  isEnglishEntry: isEnglish,
                ),
                if (i < entry.posGroups.length - 1) const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.entry,
    this.onSpeakUs,
    this.onSpeakUk,
  });

  final DictionaryEntry entry;
  final VoidCallback? onSpeakUs;
  final VoidCallback? onSpeakUk;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isEnglish = entry.lang == DictionaryLang.en;

    return Card(
      elevation: 0,
      color: colors.primaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              entry.word,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
            ),
            if (isEnglish) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _PronunciationChip(
                    label: 'UK',
                    ipa: entry.ipaUk,
                    onTap: onSpeakUk,
                  ),
                  _PronunciationChip(
                    label: 'US',
                    ipa: entry.ipaUs,
                    onTap: onSpeakUs,
                  ),
                ],
              ),
            ],
            if (entry.isFromOnline) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: colors.secondaryContainer,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.cloud_outlined,
                      size: 14,
                      color: colors.onSecondaryContainer,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Online result',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PronunciationChip extends StatelessWidget {
  const _PronunciationChip({
    required this.label,
    this.ipa,
    this.onTap,
  });

  final String label;
  final String? ipa;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: colors.surface.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.volume_up_rounded,
                size: 20,
                color: colors.primary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: colors.primary,
                ),
              ),
              if (ipa != null && ipa!.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(
                  ipa!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PosGroupCard extends StatelessWidget {
  const _PosGroupCard({
    required this.group,
    required this.isEnglishEntry,
  });

  final PosGroup group;
  final bool isEnglishEntry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Part of Speech pill
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: colors.secondaryContainer,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                group.pos,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 14),

            if (isEnglishEntry) ...[
              // 1. English definitions FIRST
              if (group.enDefinitions.isNotEmpty) ...[
                _SectionLabel(label: 'English Meaning'),
                const SizedBox(height: 6),
                _NumberedList(items: group.enDefinitions),
                if (group.thTranslations.isNotEmpty || group.examples.isNotEmpty)
                  const SizedBox(height: 16),
              ],

              // 2. Thai translations SECOND
              if (group.thTranslations.isNotEmpty) ...[
                _SectionLabel(label: 'Thai Translation'),
                const SizedBox(height: 6),
                Text(
                  group.thTranslations.join(' • '),
                  style: theme.textTheme.titleMedium?.copyWith(
                    height: 1.5,
                    color: colors.onSurface,
                  ),
                ),
                if (group.examples.isNotEmpty) const SizedBox(height: 16),
              ],

              // 3. Example sentences THIRD
              if (group.examples.isNotEmpty) ...[
                _SectionLabel(label: 'Examples'),
                const SizedBox(height: 8),
                _ExamplesList(examples: group.examples),
              ],
            ] else ...[
              // Thai input: English meanings -> Examples
              if (group.enDefinitions.isNotEmpty) ...[
                _SectionLabel(label: 'English Meaning'),
                const SizedBox(height: 6),
                _NumberedList(items: group.enDefinitions),
                if (group.examples.isNotEmpty) const SizedBox(height: 16),
              ],
              if (group.examples.isNotEmpty) ...[
                _SectionLabel(label: 'Examples'),
                const SizedBox(height: 8),
                _ExamplesList(examples: group.examples),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      label,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.primary,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.4,
      ),
    );
  }
}

class _NumberedList extends StatelessWidget {
  const _NumberedList({required this.items});
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    '${i + 1}.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    items[i],
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.45),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ExamplesList extends StatelessWidget {
  const _ExamplesList({required this.examples});
  final List<String> examples;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < examples.length; i++)
          Container(
            width: double.infinity,
            margin: EdgeInsets.only(bottom: i == examples.length - 1 ? 0 : 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(10),
              border: Border(
                left: BorderSide(color: colors.primary, width: 3),
              ),
            ),
            child: Text(
              examples[i],
              style: theme.textTheme.bodyMedium?.copyWith(
                height: 1.45,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
