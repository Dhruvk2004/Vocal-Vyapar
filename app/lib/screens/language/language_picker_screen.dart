// S31, owner: Dhruv: "Which language should I speak?" asked once, before the first call, and
// changeable from home. A plain picker, not a spoken turn; only the agent's starting language.
import 'package:flutter/material.dart';

import '../../language/call_language.dart';
import '../../theme/saaf_tokens.dart';
import '../account/account_parts.dart';

class LanguagePickerScreen extends StatefulWidget {
  const LanguagePickerScreen({
    super.key,
    required this.languages,
    this.closeOnSave = false,
  });

  final LanguageController languages;

  /// Opened from home to change it: save goes back. First time: the app moves on by itself.
  final bool closeOnSave;

  @override
  State<LanguagePickerScreen> createState() => _LanguagePickerScreenState();
}

class _LanguagePickerScreenState extends State<LanguagePickerScreen> {
  late CallLanguage? _picked = widget.languages.language;

  Future<void> _save() async {
    final picked = _picked;
    if (picked == null) return;
    final navigator = Navigator.of(context);
    await widget.languages.choose(picked);
    if (widget.closeOnSave && mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AccountPage(
      appBar: widget.closeOnSave
          ? AppBar(
              backgroundColor: SaafColors.screen,
              surfaceTintColor: SaafColors.screen,
            )
          : null,
      children: [
        Text(
          'Which language should I speak?',
          textAlign: TextAlign.center,
          style: SaafType.title.copyWith(color: SaafColors.textStrong),
        ),
        const SizedBox(height: 6),
        Text(
          'मैं किस भाषा में बात करूँ?',
          textAlign: TextAlign.center,
          style: SaafType.body.copyWith(color: SaafColors.textMuted),
        ),
        const SizedBox(height: 24),
        RadioGroup<CallLanguage>(
          groupValue: _picked,
          onChanged: (l) => setState(() => _picked = l),
          child: Column(
            spacing: 10,
            children: [
              for (final l in CallLanguage.values)
                _LanguageOption(
                  language: l,
                  selected: l == _picked,
                  onTap: () => setState(() => _picked = l),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'This is where the agent starts. Switch any time by just speaking '
          'another language.',
          textAlign: TextAlign.center,
          style: SaafType.meta,
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _picked == null ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          child: Text(widget.closeOnSave ? 'Save' : 'Continue'),
        ),
      ],
    );
  }
}

class _LanguageOption extends StatelessWidget {
  const _LanguageOption({
    required this.language,
    required this.selected,
    required this.onTap,
  });

  final CallLanguage language;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // The line under the name, without repeating it: "Tamil · Tamil and Tanglish", "Telugu".
    final subtitle = language.nativeName == language.englishName
        ? null
        : language.covers == language.englishName
        ? language.englishName
        : '${language.englishName} · ${language.covers}';
    return Material(
      color: selected ? SaafColors.blueTint : SaafColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SaafShape.cardRadius),
        side: BorderSide(
          color: selected ? SaafColors.blueButton : SaafColors.border,
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      language.nativeName,
                      style: SaafType.row.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: SaafColors.textStrong,
                      ),
                    ),
                    if (subtitle != null) Text(subtitle, style: SaafType.meta),
                  ],
                ),
              ),
              Radio<CallLanguage>(value: language),
            ],
          ),
        ),
      ),
    );
  }
}

/// Home's line for the starting language, with Change (never shown during the call, R7).
class LanguageRow extends StatelessWidget {
  const LanguageRow({super.key, required this.languages});

  final LanguageController languages;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: languages,
      builder: (context, _) {
        final l = languages.language;
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          decoration: BoxDecoration(
            color: SaafColors.card,
            borderRadius: BorderRadius.circular(SaafShape.cardRadius),
            border: Border.all(color: SaafColors.border),
          ),
          child: Row(
            spacing: 12,
            children: [
              const Icon(Icons.translate, color: SaafColors.blueText),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Agent starts in', style: SaafType.meta),
                    Text(
                      l == null
                          ? 'Not picked'
                          : l.nativeName == l.englishName
                          ? l.englishName
                          : '${l.nativeName} · ${l.englishName}',
                      style: SaafType.row.copyWith(
                        fontWeight: FontWeight.w700,
                        color: SaafColors.textStrong,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => LanguagePickerScreen(
                      languages: languages,
                      closeOnSave: true,
                    ),
                  ),
                ),
                child: const Text('Change'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Asks for the language the first time, then shows [home].
class LanguageGate extends StatelessWidget {
  const LanguageGate({super.key, required this.languages, required this.home});

  final LanguageController languages;
  final Widget home;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: languages,
      builder: (context, _) {
        if (!languages.loaded) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (languages.language == null) {
          return LanguagePickerScreen(languages: languages);
        }
        return home;
      },
    );
  }
}
