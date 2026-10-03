import 'package:flutter/material.dart';

import '../localization/app_localizations.dart';

class TermsOfUseScreen extends StatelessWidget {
  const TermsOfUseScreen({super.key});

  static const Map<String, Map<String, Object>> _copy = {
    'en': {
      'title': 'Terms of Use',
      'effective': 'Effective 2 August 2026',
      'intro':
          'By creating an account or using Freedom, you agree to these Terms and the Privacy Policy.',
      'sections': <Map<String, String>>[
        {
          'title': '1. Eligibility and account',
          'body':
              'You must be at least 13 and meet the digital-consent age in your country. Provide accurate information, protect your password, and do not impersonate another person. You are responsible for activity on your account.',
        },
        {
          'title': '2. Purpose of Freedom',
          'body':
              'Freedom is a general social networking and communication service for posts, messages, calls, friends, and groups. Dating, sexual relationships, and sexual encounters are not a primary purpose of the service.',
        },
        {
          'title': '3. Sexual content and child safety',
          'body':
              'Public nudity, pornography, sexually explicit or strongly suggestive content, sexual services or solicitation, grooming, trafficking, sexual exploitation, and non-consensual intimate imagery are prohibited. Child sexual abuse material and any sexualization or exploitation of minors are strictly prohibited. We may remove such content, preserve evidence, suspend accounts, and report it to the appropriate authorities.',
        },
        {
          'title': '4. Violence and dangerous conduct',
          'body':
              'Do not publish graphic real-world violence outside legitimate news, documentary, educational, or public-interest context. Threats, encouragement of violence, terrorism, dangerous challenges, and promotion of self-harm are prohibited.',
        },
        {
          'title': '5. Abuse and illegal activity',
          'body':
              'Hate speech, harassment, bullying, stalking, fraud, spam, malware, illegal goods or services, copyright infringement, and publishing another person’s private information without consent are prohibited.',
        },
        {
          'title': '6. Location and interactions',
          'body':
              'Freedom does not provide a feature that shares your precise live physical location with other users. Do not disclose sensitive location or personal information publicly. Posts, search, groups, and messages mean interactions are not limited only to invited friends.',
        },
        {
          'title': '7. Blocking, reports, and moderation',
          'body':
              'You can block users and report users or content. Blocking prevents direct messages and calls between the accounts. Freedom uses report-based and manual moderation and does not pre-screen every post or message. We may remove content, restrict features, suspend or delete accounts, and contact authorities when required by law.',
        },
        {
          'title': '8. Your content',
          'body':
              'You retain ownership of your content and confirm that you have the right to share it. You grant Freedom a limited license to host, process, transmit, and display it only as needed to operate and protect the service.',
        },
        {
          'title': '9. Digital goods and payments',
          'body':
              'Freedom currently does not sell digital goods or in-app purchases. If paid features are introduced, these Terms and the required store disclosures will be updated.',
        },
        {
          'title': '10. Calls and availability',
          'body':
              'Freedom is not an emergency service. Availability, delivery, and call quality are not guaranteed and may depend on your device, network, and third-party services.',
        },
        {
          'title': '11. Suspension and deletion',
          'body':
              'You may delete your account at any time. We may restrict or terminate access for violations, serious safety risks, fraud, or legal obligations. Serious or repeated violations may result in immediate action.',
        },
        {
          'title': '12. Changes and contact',
          'body':
              'We may update these Terms and will publish the current version. Questions, safety concerns, and appeals can be sent to support@myfreedomchat.org.',
        },
      ],
    },
    'uk': {
      'title': 'Правила користування',
      'effective': 'Чинні з 2 серпня 2026 року',
      'intro':
          'Створюючи акаунт або користуючись Freedom, ви погоджуєтеся з цими Правилами та Політикою конфіденційності.',
      'sections': <Map<String, String>>[
        {
          'title': '1. Вік і акаунт',
          'body':
              'Вам має бути щонайменше 13 років і ви повинні відповідати віку цифрової згоди у своїй країні. Надавайте правдиві дані, захищайте пароль і не видавайте себе за іншу особу. Ви відповідаєте за дії у своєму акаунті.',
        },
        {
          'title': '2. Призначення Freedom',
          'body':
              'Freedom — загальна соціальна мережа і сервіс спілкування для публікацій, повідомлень, дзвінків, друзів і груп. Знайомства, сексуальні стосунки чи сексуальні зустрічі не є основним призначенням сервісу.',
        },
        {
          'title': '3. Сексуальний контент і безпека дітей',
          'body':
              'Заборонені публічне оголення, порнографія, відвертий або явно сексуалізований контент, сексуальні послуги чи їх пропонування, грумінг, торгівля людьми, сексуальна експлуатація та інтимні матеріали без згоди. Матеріали сексуального насильства над дітьми, сексуалізація чи експлуатація неповнолітніх суворо заборонені. Ми можемо видалити матеріали, зберегти докази, заблокувати акаунт і повідомити компетентні органи.',
        },
        {
          'title': '4. Насильство і небезпечна поведінка',
          'body':
              'Заборонено публікувати реальні графічні сцени насильства поза належним новинним, документальним, освітнім або суспільно важливим контекстом. Заборонені погрози, заклики до насильства, тероризм, небезпечні випробування та заохочення самоушкодження.',
        },
        {
          'title': '5. Зловживання і незаконні дії',
          'body':
              'Заборонені мова ненависті, переслідування, цькування, сталкінг, шахрайство, спам, шкідливі програми, незаконні товари чи послуги, порушення авторських прав і публікація чужих приватних даних без згоди.',
        },
        {
          'title': '6. Геолокація і взаємодія',
          'body':
              'Freedom не має функції передавання іншим користувачам вашого точного поточного фізичного місцезнаходження. Не публікуйте чутливі дані про місце перебування. Через публікації, пошук, групи й повідомлення взаємодія не обмежується лише запрошеними друзями.',
        },
        {
          'title': '7. Блокування, скарги й модерація',
          'body':
              'Ви можете блокувати користувачів і скаржитися на користувачів або контент. Блокування припиняє особисті повідомлення та дзвінки між акаунтами. Freedom застосовує ручну модерацію на основі скарг і не перевіряє заздалегідь кожну публікацію чи повідомлення. Ми можемо видаляти контент, обмежувати функції, призупиняти або видаляти акаунти та звертатися до органів влади за вимогою закону.',
        },
        {
          'title': '8. Ваш контент',
          'body':
              'Ви зберігаєте права на свій контент і підтверджуєте право його поширювати. Ви надаєте Freedom обмежений дозвіл зберігати, обробляти, передавати й показувати його лише для роботи та захисту сервісу.',
        },
        {
          'title': '9. Цифрові товари й платежі',
          'body':
              'Freedom наразі не продає цифрові товари й не має покупок у застосунку. Якщо платні функції з’являться, Правила та обов’язкові відомості магазину буде оновлено.',
        },
        {
          'title': '10. Дзвінки й доступність',
          'body':
              'Freedom не є службою екстреної допомоги. Доступність, доставлення повідомлень і якість дзвінків не гарантуються та залежать від пристрою, мережі й сторонніх сервісів.',
        },
        {
          'title': '11. Обмеження і видалення',
          'body':
              'Ви можете видалити акаунт у будь-який час. Ми можемо обмежити або припинити доступ через порушення, серйозні ризики безпеці, шахрайство чи вимоги закону. Серйозне або повторне порушення може спричинити негайні дії.',
        },
        {
          'title': '12. Зміни й контакти',
          'body':
              'Ми можемо оновлювати Правила та публікуватимемо чинну версію. Питання, скарги щодо безпеки й оскарження надсилайте на support@myfreedomchat.org.',
        },
      ],
    },
    'ru': {
      'title': 'Правила использования',
      'effective': 'Действуют с 2 августа 2026 года',
      'intro':
          'Создавая аккаунт или используя Freedom, вы соглашаетесь с этими Правилами и Политикой конфиденциальности.',
      'sections': <Map<String, String>>[
        {
          'title': '1. Возраст и аккаунт',
          'body':
              'Вам должно быть не менее 13 лет, и вы должны соответствовать возрасту цифрового согласия в своей стране. Указывайте достоверные данные, защищайте пароль и не выдавайте себя за другого человека. Вы отвечаете за действия в своем аккаунте.',
        },
        {
          'title': '2. Назначение Freedom',
          'body':
              'Freedom — социальная сеть и сервис общения для публикаций, сообщений, звонков, друзей и групп. Знакомства, сексуальные отношения или сексуальные встречи не являются основной целью сервиса.',
        },
        {
          'title': '3. Сексуальный контент и безопасность детей',
          'body':
              'Запрещены публичная нагота, порнография, откровенный или явно сексуализированный контент, сексуальные услуги или их предложение, груминг, торговля людьми, сексуальная эксплуатация и интимные материалы без согласия. Материалы сексуального насилия над детьми, сексуализация или эксплуатация несовершеннолетних строго запрещены. Мы можем удалить материалы, сохранить доказательства, заблокировать аккаунт и сообщить компетентным органам.',
        },
        {
          'title': '4. Насилие и опасное поведение',
          'body':
              'Запрещены реальные графические сцены насилия вне надлежащего новостного, документального, образовательного или общественно значимого контекста. Запрещены угрозы, призывы к насилию, терроризм, опасные испытания и поощрение самоповреждения.',
        },
        {
          'title': '5. Злоупотребления и незаконные действия',
          'body':
              'Запрещены язык ненависти, преследование, травля, сталкинг, мошенничество, спам, вредоносные программы, незаконные товары или услуги, нарушение авторских прав и публикация чужих личных данных без согласия.',
        },
        {
          'title': '6. Геолокация и взаимодействия',
          'body':
              'Freedom не предоставляет другим пользователям точное текущее физическое местоположение пользователя. Не публикуйте чувствительные сведения о своем местонахождении. Из-за публикаций, поиска, групп и сообщений взаимодействия не ограничены только приглашенными друзьями.',
        },
        {
          'title': '7. Блокировка, жалобы и модерация',
          'body':
              'Вы можете блокировать пользователей и жаловаться на пользователей или контент. Блокировка прекращает личные сообщения и звонки между аккаунтами. Freedom использует ручную модерацию на основе жалоб и не проверяет заранее каждую публикацию или сообщение. Мы можем удалять контент, ограничивать функции, приостанавливать или удалять аккаунты и обращаться в органы власти по требованию закона.',
        },
        {
          'title': '8. Ваш контент',
          'body':
              'Вы сохраняете права на свой контент и подтверждаете право его распространять. Вы даете Freedom ограниченное разрешение хранить, обрабатывать, передавать и показывать его только для работы и защиты сервиса.',
        },
        {
          'title': '9. Цифровые товары и платежи',
          'body':
              'Freedom сейчас не продает цифровые товары и не содержит покупок в приложении. При появлении платных функций Правила и обязательные сведения магазина будут обновлены.',
        },
        {
          'title': '10. Звонки и доступность',
          'body':
              'Freedom не является службой экстренной помощи. Доступность, доставка сообщений и качество звонков не гарантируются и зависят от устройства, сети и сторонних сервисов.',
        },
        {
          'title': '11. Ограничение и удаление',
          'body':
              'Вы можете удалить аккаунт в любое время. Мы можем ограничить или прекратить доступ из-за нарушений, серьезных рисков безопасности, мошенничества или требований закона. Серьезное или повторное нарушение может привести к немедленным мерам.',
        },
        {
          'title': '12. Изменения и контакты',
          'body':
              'Мы можем обновлять Правила и будем публиковать действующую версию. Вопросы, жалобы по безопасности и апелляции направляйте на support@myfreedomchat.org.',
        },
      ],
    },
  };

  @override
  Widget build(BuildContext context) {
    final code = AppLanguage.instance.code;
    final copy = _copy[code] ?? _copy['en']!;
    final sections = copy['sections']! as List<Map<String, String>>;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(copy['title']! as String)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text(
            copy['effective']! as String,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            copy['intro']! as String,
            style: theme.textTheme.titleMedium?.copyWith(height: 1.4),
          ),
          const SizedBox(height: 20),
          for (final section in sections) ...[
            Text(
              section['title']!,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              section['body']!,
              style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }
}
