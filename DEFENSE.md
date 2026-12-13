# Подготовка к защите: 5–7 минут

## Что проверено по материалам

Основные требования и 10 баллов — из `docker-practical-assignment.md`. Лекция и архив преподавателя объясняют Docker и дают основу Go + Redis. Скрин Артёма напоминает показать контейнеры, создание записи, логи и остановку БД. Голосовое Захара автоматически расшифровано: уверенно различимы разбор Dockerfile/Compose, запуск, остановка и повторный запуск отдельного контейнера, POST/GET и логи. Последняя фраза про идентификаторы распознана неуверенно; это не подтверждённое новое требование. Ни удаление записей, ни UI в методичке не обязательны.

## До занятия

Открой Docker Desktop и дождись готовности. В PowerShell перейди в корень проекта. Интернет понадобится для первой загрузки образов, поэтому заранее выполни `docker compose up -d --build --wait`. Потом можно остановить проект обычным `docker compose down`, сохранив том. Проверь доступность репозитория на GitHub для преподавателя. Файлы Dockerfile, compose.yaml и README должны быть под рукой.

## 0:00–0:40. Объяснить проект

«Я адаптировал Go + Redis из примера преподавателя. Вместо счётчика сделал API заметок: POST создаёт запись, GET читает список. Приложение собирается из моего Dockerfile, Redis запускается готовым образом. Git, Docker и Compose — всё, что требуется на машине проверяющего».

## 0:40–1:40. Запустить, создать и прочитать

```powershell
docker compose up -d --build --wait
docker compose ps
$url = 'http://localhost:18080'
Invoke-RestMethod "$url/notes" -Method Post -ContentType application/json -Body '{"text":"Defense note"}'
Invoke-RestMethod "$url/notes" | ConvertTo-Json
docker compose logs --tail=10 app
```

Покажи два сервиса и состояние healthy. Запомни текст `Defense note`. Расскажи, что `18080` — порт компьютера, `8080` — порт app внутри контейнера. Redis не имеет опубликованного порта.

## 1:40–2:40. Пересоздать контейнеры

```powershell
docker compose down
docker volume ls --filter label=com.docker.compose.project=docker-practice7
docker compose up -d --wait
Invoke-RestMethod "$url/notes" | ConvertTo-Json
```

«Контейнеры новые, запись осталась. Данные в именованном томе `docker-practice7_redis-data`, смонтированном в `/data` Redis. AOF сохраняет операции на диск. Имя тома зависит от имени проекта Compose». Если каталог назван иначе, фактическое имя покажет `docker volume ls`.

## 2:40–3:40. Остановить БД и показать диагностику

```powershell
docker compose stop redis
docker compose ps -a
curl.exe -i "$url/notes"
docker compose logs --tail=10 app redis
docker compose up -d --wait redis
curl.exe -i "$url/notes"
```

«Приложение работает, но запрос к данным даёт 503. Лог показывает ошибку обращения к Redis. После запуска БД запрос снова даёт 200 и те же данные. Перезапуск app не нужен». Состояние healthcheck меняется с интервалом, поэтому сразу после stop app ещё может показывать healthy.

## 3:40–5:00. Dockerfile и кэш

Открой Dockerfile и покажи два FROM. «В build есть Go и зависимости; `go build` создаёт `/notes`. В runtime только Alpine и скопированный бинарник. Компилятор и исходники остаются в стадии сборки. UID 10001 запускает приложение без root».

«Сначала копируются go.mod и go.sum и скачиваются зависимости. Только потом main.go. Поэтому правка кода повторяет копирование и компиляцию, но не скачивание модулей». Покажи реальные строки `RUN go mod download` / `CACHED` и `COPY main.go` / `DONE` в README или журнале cache-after из evidence. Если попросят повторить, команды есть в README; компиляция займёт некоторое время.

## 5:00–6:00. Compose и вопросы

Покажи `build`, `image`, `environment`, `depends_on`, `healthcheck`, `volumes` и `ports`.

| Вопрос | Ответ своими словами |
|---|---|
| Образ и контейнер? | Образ — шаблон файлов и настроек; контейнер — созданный из него экземпляр с процессом и своим слоем записи. |
| Контейнер — виртуальная машина? | Контейнер использует ядро Linux-хоста. В Windows Docker Desktop запускает Linux-среду через виртуализацию, обычно WSL 2. |
| RUN и CMD? | RUN — при сборке; CMD — команда по умолчанию при старте контейнера. |
| COPY --from? | Берёт файл из другой стадии сборки, у нас бинарник `/notes`. |
| Зачем .dockerignore? | Исключает файлы из контекста сборки: .git, локальные настройки и прочее. |
| Чем отличается .gitignore? | Управляет добавлением файлов в Git; сам по себе не исключает их из Docker-контекста. |
| Что такое контекст? | Каталог входных файлов для сборки; точка в `docker build .` означает текущий каталог. |
| Почему redis, а не localhost? | Redis — другой сервис в сети Compose; localhost в app указывает на app. |
| EXPOSE публикует порт? | Нет, это описание. Доступ с хоста задаётся ports или docker run -p. |
| Для чего healthcheck? | Отличает работающий процесс от готового сервиса; redis-cli ping проверяет, что Redis отвечает. |
| Достаточно depends_on без condition? | Порядок запуска не гарантирует готовность БД. Поэтому ждём service_healthy. |
| Что делает --wait? | Ждёт состояния running/healthy сервисов; у нас healthcheck есть у обоих. |
| stop и down? | stop останавливает существующие контейнеры; down удаляет контейнеры и сеть проекта. |
| down и down -v? | Обычный down сохраняет том; -v удаляет именованный том проекта с данными. |
| Зачем Redis AOF, если есть том? | Том сохраняет файлы; AOF заставляет Redis записывать изменения в файлы. Нужны оба механизма. |
| Где схема БД? | В Redis нет SQL-таблиц. Список notes создаётся автоматически при первом RPUSH. |
| Как создать и прочитать запись в БД напрямую? | `docker compose exec redis redis-cli LRANGE notes 0 -1` показывает список. Основная демонстрация записи выполняется через HTTP POST. |
| Можно войти в контейнер? | `docker compose exec app sh`; выйти командой exit. |
| Как показать процессы/образы/логи? | `docker compose ps -a`, `docker image ls`, `docker compose logs --tail=20 app redis`. |
| Что будет после изменения зависимостей? | Изменение go.mod/go.sum нарушит кэш COPY и последующих шагов, включая загрузку модулей. |
| Зачем отдельное имя проекта для чистого старта? | Чтобы создать отдельную сеть и новый том, а не использовать данные предыдущего опыта. |
| Как версия Go выбирается? | Базовым образом golang в Dockerfile. Локальный Go на хосте не нужен. |

## Если попросят сделать запись прямо внутри контейнера

HTTP-запрос из контейнера app к его собственному серверу:

```powershell
docker compose exec app wget -qO- --header='Content-Type: application/json' --post-data='{"text":"From container"}' http://127.0.0.1:8080/notes
docker compose exec redis redis-cli LRANGE notes 0 -1
```

При проблемах с кавычками PowerShell используй уже проверенный HTTP POST с хоста, затем `redis-cli LRANGE` для показа хранения. Если преподаватель просит именно команду Redis:

```powershell
docker compose exec redis redis-cli RPUSH notes 'Direct Redis note'
Invoke-RestMethod "$url/notes" | ConvertTo-Json
```

## Самопроверка без подсказки

Объясни каждую строку Dockerfile и compose.yaml. Затем самостоятельно покажи POST, GET, down/up, stop redis, logs, восстановление. Если можешь объяснить, почему запись сохранилась и почему `localhost` не подходит для адреса БД, основная часть защиты подготовлена.
