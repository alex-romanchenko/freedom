import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';
import '../services/safety_service.dart';

Future<void> showReportContentSheet(
  BuildContext context, {
  required String entityType,
  required int entityId,
  int? reportedUserId,
}) async {
  final rootContext = context;
  final code = AppLanguage.instance.code;
  final copy = _copy[code] ?? _copy['en']!;

  final submitted = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    builder: (_) => _ReportContentSheet(
      entityType: entityType,
      entityId: entityId,
      reportedUserId: reportedUserId,
      copy: copy,
    ),
  );
  if (submitted == true && rootContext.mounted) {
    ScaffoldMessenger.of(
      rootContext,
    ).showSnackBar(SnackBar(content: Text(copy['sent']!)));
  }
}

class _ReportContentSheet extends StatefulWidget {
  final String entityType;
  final int entityId;
  final int? reportedUserId;
  final Map<String, String> copy;

  const _ReportContentSheet({
    required this.entityType,
    required this.entityId,
    required this.reportedUserId,
    required this.copy,
  });

  @override
  State<_ReportContentSheet> createState() => _ReportContentSheetState();
}

class _ReportContentSheetState extends State<_ReportContentSheet> {
  final details = TextEditingController();
  String? selectedReason;
  bool submitting = false;

  @override
  void dispose() {
    details.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final reason = selectedReason;
    if (reason == null || submitting) return;

    setState(() => submitting = true);
    try {
      await SafetyService().report(
        entityType: widget.entityType,
        entityId: widget.entityId,
        reportedUserId: widget.reportedUserId,
        reason: reason,
        details: details.text.trim(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => submitting = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(widget.copy['error']!)));
    }
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.92,
    ),
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        18,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.copy['title']!,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(widget.copy['subtitle']!),
            const SizedBox(height: 14),
            for (final reason in _reasons)
              RadioListTile<String>(
                value: reason,
                groupValue: selectedReason,
                contentPadding: EdgeInsets.zero,
                title: Text(widget.copy[reason]!),
                onChanged: submitting
                    ? null
                    : (value) => setState(() => selectedReason = value),
              ),
            TextField(
              controller: details,
              enabled: !submitting,
              maxLength: 1000,
              maxLines: 3,
              decoration: InputDecoration(labelText: widget.copy['details']),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: selectedReason == null || submitting ? null : submit,
              icon: submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.flag_outlined),
              label: Text(widget.copy['submit']!),
            ),
          ],
        ),
      ),
    ),
  );
}

const _reasons = [
  'spam',
  'harassment',
  'hate',
  'sexual',
  'violence',
  'scam',
  'other',
];
const _copy = {
  'en': {
    'title': 'Report',
    'subtitle': 'Tell us what is wrong. Reports are reviewed by Freedom.',
    'spam': 'Spam',
    'harassment': 'Harassment or bullying',
    'hate': 'Hate speech',
    'sexual': 'Sexual content',
    'violence': 'Violence or threats',
    'scam': 'Scam or fraud',
    'other': 'Other',
    'details': 'Additional details',
    'submit': 'Submit report',
    'sent': 'Report submitted',
    'error': 'Could not submit report',
  },
  'uk': {
    'title': 'Поскаржитися',
    'subtitle': 'Опишіть проблему. Скаргу перевірить команда Freedom.',
    'spam': 'Спам',
    'harassment': 'Переслідування або цькування',
    'hate': 'Мова ненависті',
    'sexual': 'Сексуальний контент',
    'violence': 'Насильство або погрози',
    'scam': 'Шахрайство',
    'other': 'Інше',
    'details': 'Додаткові відомості',
    'submit': 'Надіслати скаргу',
    'sent': 'Скаргу надіслано',
    'error': 'Не вдалося надіслати скаргу',
  },
  'ru': {
    'title': 'Пожаловаться',
    'subtitle': 'Опишите проблему. Жалобу проверит команда Freedom.',
    'spam': 'Спам',
    'harassment': 'Преследование или травля',
    'hate': 'Язык ненависти',
    'sexual': 'Сексуальный контент',
    'violence': 'Насилие или угрозы',
    'scam': 'Мошенничество',
    'other': 'Другое',
    'details': 'Дополнительные сведения',
    'submit': 'Отправить жалобу',
    'sent': 'Жалоба отправлена',
    'error': 'Не удалось отправить жалобу',
  },
};
