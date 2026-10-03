import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _copy = {
    'en': {
      'title': 'Privacy Policy',
      'updated': 'Last updated: July 27, 2026',
      'intro':
          'Freedom is a social and messaging application. This policy explains what data we process and how you can control it.',
      'sections': [
        [
          'Data we collect',
          'Account information, profile details, content you publish or send, contacts and friendship activity, device notification tokens, call connection data, and technical diagnostics required to operate the service.',
        ],
        [
          'How we use data',
          'We use this data to provide accounts, chats, calls, notifications, media sharing, security, abuse prevention, and service maintenance. We do not sell personal data.',
        ],
        [
          'Media and permissions',
          'Camera, microphone, photos, files, and notification permissions are used only for features you choose. You can change permissions in Android settings.',
        ],
        [
          'Storage and security',
          'Data is transmitted over encrypted HTTPS connections. Content remains stored while your account is active or as required for security and legal obligations.',
        ],
        [
          'Your choices',
          'You can edit profile information, sign out, and permanently delete your account from Profile > Options > Delete account. Account deletion removes your account and associated data and cannot be undone.',
        ],
        [
          'Contact',
          'Questions about privacy can be sent to support@myfreedomchat.org.',
        ],
      ],
    },
    'uk': {
      'title': 'Політика конфіденційності',
      'updated': 'Останнє оновлення: 27 липня 2026 року',
      'intro':
          'Freedom — соціальний застосунок і месенджер. Ця політика пояснює, які дані ми обробляємо та як ви можете ними керувати.',
      'sections': [
        [
          'Які дані ми збираємо',
          'Дані акаунта і профілю, опублікований або надісланий контент, контакти та дружні зв’язки, токени сповіщень пристрою, технічні дані дзвінків і діагностику, необхідну для роботи сервісу.',
        ],
        [
          'Як ми використовуємо дані',
          'Дані потрібні для акаунтів, чатів, дзвінків, сповіщень, обміну медіа, безпеки та підтримки сервісу. Ми не продаємо персональні дані.',
        ],
        [
          'Медіа та дозволи',
          'Камера, мікрофон, фото, файли та сповіщення використовуються лише для обраних вами функцій. Дозволи можна змінити в налаштуваннях Android.',
        ],
        [
          'Зберігання та безпека',
          'Дані передаються через зашифроване HTTPS-з’єднання. Контент зберігається, поки акаунт активний, або протягом строку, необхідного для безпеки та виконання законодавчих вимог.',
        ],
        [
          'Ваші можливості',
          'Ви можете редагувати профіль, вийти або назавжди видалити акаунт через Профіль > Опції > Видалити акаунт. Видалення є незворотним і видаляє акаунт та пов’язані дані.',
        ],
        [
          'Контакти',
          'Питання щодо конфіденційності можна надіслати на support@myfreedomchat.org.',
        ],
      ],
    },
    'ru': {
      'title': 'Политика конфиденциальности',
      'updated': 'Последнее обновление: 27 июля 2026 года',
      'intro':
          'Freedom — социальное приложение и мессенджер. Эта политика объясняет, какие данные мы обрабатываем и как вы можете ими управлять.',
      'sections': [
        [
          'Какие данные мы собираем',
          'Данные аккаунта и профиля, опубликованный или отправленный контент, контакты и дружеские связи, токены уведомлений устройства, технические данные звонков и диагностику, необходимую для работы сервиса.',
        ],
        [
          'Как мы используем данные',
          'Данные нужны для аккаунтов, чатов, звонков, уведомлений, обмена медиа, безопасности и поддержки сервиса. Мы не продаём персональные данные.',
        ],
        [
          'Медиа и разрешения',
          'Камера, микрофон, фото, файлы и уведомления используются только для выбранных вами функций. Разрешения можно изменить в настройках Android.',
        ],
        [
          'Хранение и безопасность',
          'Данные передаются через зашифрованное HTTPS-соединение. Контент хранится, пока аккаунт активен, или в течение срока, необходимого для безопасности и выполнения требований закона.',
        ],
        [
          'Ваши возможности',
          'Вы можете изменить профиль, выйти или навсегда удалить аккаунт через Профиль > Опции > Удалить аккаунт. Удаление необратимо и удаляет аккаунт и связанные данные.',
        ],
        [
          'Контакты',
          'Вопросы о конфиденциальности можно отправить на support@myfreedomchat.org.',
        ],
      ],
    },
  };

  @override
  Widget build(BuildContext context) {
    final code = AppLanguageScope.of(context).code;
    final copy = _copy[code] ?? _copy['en']!;
    final sections = copy['sections'] as List<List<String>>;

    return Scaffold(
      appBar: AppBar(title: Text(copy['title'] as String)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text(
            copy['updated'] as String,
            style: TextStyle(color: Theme.of(context).colorScheme.outline),
          ),
          const SizedBox(height: 16),
          Text(
            copy['intro'] as String,
            style: const TextStyle(fontSize: 16, height: 1.5),
          ),
          for (final section in sections) ...[
            const SizedBox(height: 24),
            Text(
              section[0],
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(section[1], style: const TextStyle(fontSize: 15, height: 1.5)),
          ],
        ],
      ),
    );
  }
}
