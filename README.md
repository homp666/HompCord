<p align="center">
  <img src="media/hompcord.png" width="108" alt="HompCord">
</p>

<h1 align="center">HompCord</h1>
<p align="center">Неофіційний клієнт Discord для Windows x64 на Rust та egui</p>
<p align="center">
  <a href="https://github.com/homp666/HompCord/releases/latest/download/HompCord-Setup.msi"><strong>Завантажити інсталятор MSI</strong></a>
  &nbsp; · &nbsp; <a href="https://github.com/homp666/HompCord/releases/latest">Останній випуск і SHA-256</a>
  &nbsp; · &nbsp; <a href="https://homp666.github.io/hompcord.html">Сайт</a>
</p>

![Демоверсія HompCord із тестовим чатом](media/chat.png)

## Перший запуск

1. Якщо попередня версія вже працює, завершіть її через меню значка в треї.
2. Відкрийте **HompCord-Setup.msi**. За бажанням позначте «Створити ярлик на робочому столі» та натисніть «Встановити».
3. Відкрийте **HompCord Demo** через меню «Пуск», щоб спробувати програму на тестових даних без входу. Для звичайного запуску виберіть **HompCord**.

Для сторінки входу потрібен [Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/microsoft-edge/webview2/). Оновлення встановлюються вручну поверх попередньої версії. Щоб видалити програму, вийдіть з облікових записів, закрийте клієнт і відкрийте «Інстальовані програми» в параметрах Windows.

## Оформлення

У налаштуваннях вигляду виберіть кольори чату. У розділі плагінів увімкніть потрібні функції.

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

## Поширення

Вихідний код HompCord закритий. Клієнт доступний лише як MSI для Windows x64. У репозиторії опубліковано документацію, ліцензії та знімки деморежиму. Програма призначена для некомерційного використання. Умови наведені у [LICENSE](LICENSE) та [повідомленнях про сторонні компоненти](THIRD_PARTY_NOTICES.md). Торговельні марки належать відповідним власникам.

Збірка [homp](https://github.com/homp666) · Windows x64
