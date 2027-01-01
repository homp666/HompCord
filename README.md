<p align="center">
  <img src="media/hompcord.png" width="108" alt="HompCord">
</p>

<h1 align="center">HompCord</h1>
<p align="center">Неофіційний клієнт Discord для Linux x86_64, Windows x64, macOS (Rust / egui) та iOS 16+ (Rust / egui / Metal / SwiftUI)</p>
<p align="center">
  <a href="https://github.com/homp666/HompCord/releases/tag/v0.7.0"><strong>Завантажити для Linux (Arch / tar.gz)</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/homp666/HompCord/releases/download/v0.7.0/HompCord-Setup.msi"><strong>Завантажити для Windows (MSI)</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/homp666/HompCord/releases/download/v0.7.0/HompCord-0.7.0-macos-universal.dmg"><strong>macOS (DMG)</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/homp666/HompCord/releases/download/v0.7.0/HompCord-iOS.ipa"><strong>iOS (IPA без підпису, збірка 13)</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/homp666/HompCord/releases">Усі випуски і SHA-256</a>
  &nbsp; · &nbsp; <a href="https://homp666.github.io/hompcord.html">Сайт</a>
</p>

## HompCord 0.7.0 · Linux, Windows, macOS та iOS

У **Налаштуваннях → Оформлення → Theme Studio** виберіть два кольори градієнта або додайте третій посередині. Змініть кут та інтенсивність і подивіться, як виглядатиме повідомлення на цьому тлі. Індикатор контрасту допоможе оцінити читабельність тексту.

Натисніть **Застосувати тему**, щоб змінити оформлення. Щоб повернутися до палітри пізніше, дайте їй назву та натисніть **Зберегти тему**. Локально можна зберегти до 12 тем. Якщо ви використовуєте власний CSS або QuickCSS, вимкніть його перед застосуванням градієнта.

![Theme Studio у деморежимі HompCord 0.7.0](media/hompcord-studio.png)

## Linux x86_64

[Пакет для Arch Linux та EndeavourOS](https://github.com/homp666/HompCord/releases/download/v0.7.0/hompcord-0.7.0-3-x86_64.pkg.tar.zst) · [Архів для запуску без встановлення](https://github.com/homp666/HompCord/releases/download/v0.7.0/HompCord-0.7.0-linux-x86_64.tar.gz) · [Перевірка, встановлення та залежності](packaging/linux/README.md)

Після встановлення запустіть **HompCord** у меню застосунків або `hompcord --demo` у терміналі. Пакет 0.7.0-3 встановлює залежність `gst-plugins-good`, потрібну для аудіо на сторінці входу. У Wayland потрібен XWayland. Архів використовує системні бібліотеки, сумісні зі збіркою Arch.

<details>
<summary>Деморежим у Linux</summary>

![HompCord 0.7.0 у Linux з тестовим чатом](media/linux.png)

</details>

## Перший запуск у Windows

1. Якщо попередня версія вже працює, завершіть її через меню значка в треї.
2. Відкрийте **HompCord-Setup.msi**. За бажанням позначте «Додати ярлик HompCord на робочий стіл» та натисніть «Встановити».
3. Натисніть **Спробувати демо**, щоб відкрити тестовий чат без входу, або **Відкрити HompCord**, щоб перейти до клієнта. Обидва режими можна запускати з меню «Пуск».

Для сторінки входу потрібен [Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/). Оновлення встановлюються вручну поверх попередньої версії. Щоб видалити програму, вийдіть з облікових записів, закрийте клієнт і відкрийте «Інстальовані програми» в параметрах Windows.

## Плагіни

Угорі налаштувань відкрийте **Плагіни HompCord**. Натисніть зірочку біля назви, щоб закріпити плагін. Виберіть **Лише закріплені**, щоб шукати серед обраних. Зірочка зберігає позицію плагіна в списку, а перемикач праворуч вмикає його.

![Пошук і закріплення плагінів](media/hompcord-plugins.png)

<details>
<summary>Переглянути теми та вікно «Про програму»</summary>

![Кольорові теми](media/themes.png)
![Про HompCord](media/about.png)

</details>

## Перед входом

HompCord не пов’язаний із Discord Inc. та має доступ до вашого сеансу під час роботи. Використання стороннього клієнта може призвести до обмеження акаунта. Нікому не надсилайте паролі, QR-коди, токени, коди підтвердження або журнали входу.

Інсталятор без цифрового підпису. Зіставте SHA-256 зі значенням на сторінці релізу. У PowerShell з папки завантаження виконайте

```powershell
Get-FileHash .\HompCord-Setup.msi -Algorithm SHA256
```

## Вихідний код 0.7.0

У [apps/hompcord](apps/hompcord) розташований клієнт, у [crates](crates) — бібліотеки для Discord, голосового зв’язку та плагінів. Готові збірки для обох систем доступні у [випуску 0.7.0](https://github.com/homp666/HompCord/releases/tag/v0.7.0).

Для [Linux](packaging/linux/README.md) є окрема інструкція. Для Windows потрібні Rust 1.98 або новіший, ціль Windows x64 MSVC та [зовнішні ресурси](RESOURCES.md). Без них збірка з чистого клону неповна. Після додавання ресурсів запустіть `cargo build --locked --release -p hompcord`.

## macOS · Apple Silicon та Intel

Відкрийте універсальний DMG і перетягніть HompCord у «Програми». У застосунку локальний підпис ad hoc. Він не має підпису Developer ID і нотаризації Apple, тому macOS може заблокувати запуск. Перевірено склад універсального файла, вікно входу й деморежим на комп’ютері GitHub Actions. Вхід в обліковий запис та дзвінки на Mac не перевірено.

[Як зібрати застосунок для Mac](packaging/macos/README.md)

## iPhone та iPad · iOS 16+

У [збірці 13](apps/ios/README.md) стартовий екран малює Rust/egui через Metal. Ядро Rust підключається до API та Gateway Discord. Розмова, налаштування й системна панель вкладок використовують SwiftUI та UIKit.

- **Увійти в HompCord** відкриває вхід у клієнт із плагінами й 24 градієнтами з десктопної версії. Проведіть від лівого краю екрана, щоб побачити канали. Чернетка залишається в чаті під час перемикання каналів.
- **Вебрежим Discord** відкриває discord.com в окремому приватному вікні без тем і плагінів HompCord. Закриття вікна завершує локальний сеанс.
- **Спробувати демо** відкриває тестові чати без входу.

У **Налаштуваннях** можна знайти Nitro, передплати, подарунки, прискорення серверів і магазин. Під час купівлі HompCord відкриває discord.com. Там перевірте остаточну ціну й умови. У розділі **З’єднання з Discord** видно, чи отримав клієнт дані вашого акаунта. Кнопка перевірки API працює й без входу.

IPA поширюється без підпису. Завантаження IPA не встановлює програму. Для підпису й встановлення підійде [SideStore](https://docs.sidestore.io/docs/installation/prerequisites) або AltStore Classic. На симуляторі перевірено старт, форму входу у вебрежимі, демочат і перехід до Nitro. Вхід, звук і трансляції на фізичному iPhone ще не перевірено.

У збірці 13 для тестування доступні голосові канали, особисті дзвінки, перегляд Go Live та показ вмісту HompCord через ReplayKit. **Під час показу учасники бачать відкриті чати.** Згортання застосунку завершує показ. [Як почати дзвінок і трансляцію](https://github.com/homp666/HompCord/blob/main/apps/ios/README.md#дзвінки-та-go-live-на-iphone).

<p align="center">
  <img src="media/iphone-start.png" width="240" alt="Стартовий екран HompCord на симуляторі iPhone">
  <img src="media/iphone-settings.png" width="240" alt="Налаштування HompCord у деморежимі">
  <img src="media/iphone-nitro.png" width="240" alt="Сторінка Nitro у деморежимі">
</p>
<p align="center">
  <img src="media/iphone-channels.png" width="240" alt="Сервери й канали в деморежимі">
  <img src="media/iphone-demo.png" width="240" alt="Демочат на симуляторі iPhone">
  <img src="media/iphone-connection.png" width="240" alt="Стан з’єднання у деморежимі">
</p>

## Ліцензія

Код HompCord доступний за умовами [PolyForm Noncommercial 1.0.0](LICENSE). Для голосового модуля та сторонніх компонентів діють окремі [умови](THIRD_PARTY_NOTICES.md). Торговельні марки належать відповідним власникам.

Збірка [homp](https://github.com/homp666) · Linux x86_64 · Windows x64 · macOS · iOS
