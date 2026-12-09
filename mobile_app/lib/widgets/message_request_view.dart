import 'dart:ui';

import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';

class MessageRequestView extends StatelessWidget {
  const MessageRequestView({
    super.key,
    required this.name,
    required this.busy,
    required this.failed,
    required this.onAction,
  });

  final String name;
  final bool busy;
  final bool failed;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: IgnorePointer(
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    for (final alignment in [
                      Alignment.centerLeft,
                      Alignment.centerRight,
                      Alignment.centerLeft,
                    ])
                      Align(
                        alignment: alignment,
                        child: Container(
                          width: 144,
                          height: 42,
                          margin: const EdgeInsets.only(bottom: 18),
                          decoration: BoxDecoration(
                            color: colors.secondaryContainer,
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 32)
                      .clamp(0.0, double.infinity)
                      .toDouble(),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Card(
                      color: colors.surface,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Icon(
                              Icons.chat_bubble_outline,
                              color: colors.primary,
                              size: 30,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              context.tr('message_request'),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              context.tr(
                                'message_request_description',
                                values: {'name': name},
                              ),
                              textAlign: TextAlign.center,
                            ),
                            if (failed) ...[
                              const SizedBox(height: 8),
                              Text(
                                context.tr('message_request_error'),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: colors.error),
                              ),
                            ],
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: busy ? null : () => onAction('open'),
                              child: Text(context.tr('message_request_open')),
                            ),
                            OutlinedButton(
                              onPressed: busy ? null : () => onAction('ignore'),
                              child: Text(context.tr('ignore')),
                            ),
                            FilledButton(
                              style: FilledButton.styleFrom(
                                backgroundColor: colors.error,
                                foregroundColor: colors.onError,
                              ),
                              onPressed: busy ? null : () => onAction('block'),
                              child: Text(
                                context.tr('message_request_block'),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
