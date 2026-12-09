<p align="center">
  <img src="Resources/Droplet.png" width="104" height="104" alt="Значок Droplet">
</p>

<h1 align="center">Droplet</h1>

<p align="center">Голосовые заметки в строке меню macOS.</p>
<p align="center"><a href="https://github.com/egoar777/droplet/releases/latest">Скачать Droplet</a> · macOS 26+ · Apple Silicon и Intel</p>

## Проморолик

[![Droplet в действии](Resources/Droplet-promo.webp)](https://github.com/egoar777/droplet/releases/download/v1.7.1/Droplet-promo.mp4)

[Скачать проморолик со звуком (MP4)](https://github.com/egoar777/droplet/releases/download/v1.7.1/Droplet-promo.mp4) · 29 с

## Как пользоваться

1. **Начать запись.** Нажмите на микрофон в строке меню, затем на стеклянную каплю. Она растянется в капсулу с таймером и подсветкой, которая реагирует на голос.
2. **Сохранить заметку.** Нажмите на квадрат в капсуле. Droplet сохранит запись в формате M4A и свернётся обратно в каплю.
3. **Прослушать запись.** Щёлкните правой кнопкой по микрофону и выберите «Голосовые заметки». Из списка можно воспроизвести запись или показать её в Finder.
4. **Изменить цвет волны.** Выберите «Цвет волны…» в том же меню. В стеклянной панели есть готовые палитры и редактор четырёх оттенков с живым предпросмотром.

## Установка

Распакуйте `Droplet-macOS.zip` из раздела Releases, переместите `Droplet.app` в «Программы» и откройте его. Значок микрофона появится в строке меню. При первой записи macOS запросит доступ к микрофону.

Заметки хранятся локально в `~/Library/Application Support/Droplet/Recordings`. Команда «Открыть папку записей» в меню покажет их в Finder.

## Сборка

Нужны Xcode и SDK macOS 26 или новее. Droplet использует SwiftUI для интерфейса, AppKit для строки меню и AVFoundation для звука.

```sh
./build.sh
open build/Droplet.app
```

Скрипт собирает универсальный бинарник для Apple Silicon и Intel и подписывает приложение локальной подписью.

Анимация стеклянной капли вдохновлена работой Жолта Качо. [Liquid Glass Voice Recorder на Kites Motion](https://kitesmotion.com/a/liquid-glass-voice-recorder-513751)
