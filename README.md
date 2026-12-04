# Zapret

Приложение для macOS, которое открывает Steam Store и Community, если провайдер режет их по DPI (SNI в TLS ClientHello). VPN не используется. Загрузки игр идут напрямую, мимо локального прокси.

Движок — [SpoofDPI](https://github.com/xvzc/SpoofDPI): локальный HTTP-прокси, который дробит ClientHello. Zapret запускает его, поднимает PAC и включает системный автопрокси только для нужных доменов.

## Как это устроено

При включении:

1. Стартует `spoofdpi` на `127.0.0.1:18080` (DNS-over-HTTPS, split mode `sni`).
2. На `127.0.0.1:18081` отдаётся PAC.
3. Для активных сетевых служб включается автоматическая настройка прокси.

PAC отправляет в прокси только веб-часть Steam:

- `steampowered.com`
- `steamcommunity.com`
- `steamstatic.com`
- `steamgames.com`
- `steam-chat.com`
- `steam.tv`

CDN и депо (`steamcontent.com`, `steamusercontent.com`, `steamserver.net`, `cm.steampowered.com`, Akamai/Fastly pipe и похожие хосты) и весь остальной трафик идут `DIRECT`.

При выключении и при выходе из приложения процесс SpoofDPI останавливается, автопрокси выключается.

Ограничение: обход действует на программы, которые уважают системный прокси. Клиент Steam и браузеры — да. Блокировка по IP, UDP и QUIC этим не снимается.

## Требования

- macOS 14 или новее, Apple Silicon
- Xcode Command Line Tools (`xcode-select --install`)
- [Homebrew](https://brew.sh)
- SpoofDPI:

```bash
brew install spoofdpi
```

## Сборка и установка

Из корня репозитория:

```bash
./scripts/install.sh
```

Скрипт собирает `dist/Zapret.app`, копирует его в `~/Applications` и открывает. Каталог `dist/` в git не хранится.

Только сборка, без установки:

```bash
./scripts/build.sh
open dist/Zapret.app
```

Если macOS блокирует запуск неподписанного приложения: правый клик по Zapret → «Открыть» → «Открыть».

## Использование

1. Открыть Zapret.
2. Нажать «Включить».
3. Полностью перезапустить Steam, если он уже был запущен, чтобы клиент подхватил прокси.
4. Открыть Store или Community.

Выключение — кнопка «Выключить» в окне или пункт в меню щита в строке меню. «Выйти» в том же меню сначала выключает обход.

Лог SpoofDPI: `~/Library/Application Support/Zapret/spoofdpi.log`.
