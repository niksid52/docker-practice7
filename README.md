# Практика 7: заметки в Docker

HTTP API на Go с Redis. Основа — пример преподавателя `docker-demo/03-compose` из архива к лекции «Docker для разработчика». Сохранены Go-модуль с Redis-клиентом и принцип двухстадийной сборки; счётчик заменён созданием и чтением заметок. Добавлены JSON API, проверка доступности БД, HTTP 503 при отказе Redis, проверки готовности обоих сервисов и запуск приложения непривилегированным пользователем.

Это адаптация преподавательского примера, а не копия работ одногруппников. Репозитории https://github.com/1Zahar4ik0/docker_practice и https://github.com/tem1dy/hive-notes просмотрены как дополнительные примеры оформления и демонстрации.

## Быстрый запуск

Нужны Git, запущенный Docker Desktop в режиме Linux containers и Docker Compose. Go и Redis на хост устанавливать не нужно. Первая сборка требует доступа к Docker Hub и Go Module Proxy.

Из корня репозитория:

```powershell
docker compose up -d --build --wait
docker compose ps
```

API: http://localhost:18080. На этом компьютере Windows отклонила привязку к 8080, поэтому выбран порт 18080. Порт приложения внутри контейнера остался 8080.

```powershell
$url = 'http://localhost:18080'
Invoke-RestMethod "$url/notes" -Method Post -ContentType 'application/json' -Body '{"text":"My Docker note"}'
Invoke-RestMethod "$url/notes" | ConvertTo-Json
```

POST возвращает HTTP 201 и созданный текст; GET — HTTP 200 и массив `notes`. До первой записи массив пуст. Неверный JSON или пустой `text` дают HTTP 400. `GET /health` проверяет Redis, `GET /` показывает описание API.

Для curl в PowerShell удобно передавать JSON через файл, чтобы избежать различий кавычек между версиями оболочки:

```powershell
'{"text":"Curl note"}' | Set-Content -Encoding ascii "$env:TEMP/practice7-note.json"
curl.exe -i -H 'Content-Type: application/json' --data-binary "@$env:TEMP/practice7-note.json" http://localhost:18080/notes
curl.exe -i http://localhost:18080/notes
```

Остановка с сохранением данных: `docker compose down`. Команда `docker compose down -v` удаляет том вместе с заметками; для опыта сохранения данных она не подходит.

## Устройство

`Dockerfile`: стадия `build` использует `golang:1.25-alpine`. Сначала копируются `go.mod` и `go.sum`, затем `RUN go mod download`, затем `main.go` и компиляция. Изменение только исходника сохраняет кэш зависимостей. `go.sum` содержит контрольные суммы модулей.

Стадия `runtime` использует `alpine:3.22` и получает через `COPY --from=build` только `/notes` → `/app/notes`. В ней нет компилятора Go, исходников и кэша модулей. `CGO_ENABLED=0` позволяет запускать бинарник без C-библиотек приложения. Alpine оставлен для небольшой среды запуска и BusyBox `wget`, которым выполняется healthcheck. Приложение работает от UID/GID 10001. `RUN` выполняется при сборке, `CMD` задаёт команду запуска. `EXPOSE` документирует порт; публикацию делает `ports` в Compose.

`.dockerignore` исключает `.git`, `.env`, локальные настройки, журналы и результаты опытов из контекста сборки. `.gitignore` отдельно исключает локальные настройки из Git.

`compose.yaml` описывает два сервиса:

| Сервис | Назначение | Доступ |
|---|---|---|
| app | Собирается из Dockerfile, HTTP API | `127.0.0.1:18080` → контейнер `8080` |
| redis | Готовый образ `redis:7-alpine` | Только сеть Compose, `redis:6379` |

Compose автоматически создаёт сеть `<имя-проекта>_default`. Приложение получает `REDIS_ADDR=redis:6379` через окружение. `redis` — DNS-имя сервиса. `localhost` внутри app означал бы сам контейнер app.

`redis-cli ping` проверяет готовность БД. `depends_on: condition: service_healthy` задерживает запуск app до готовности Redis. `--wait` ждёт готовности сервисов; app проверяется запросом `/health`. Это проверка запуска, а не механизм автоматического восстановления БД при отказе.

Redis хранит список в ключе `notes`; структура создаётся командой RPUSH при первой записи, отдельные миграции не нужны. Включён AOF, файлы лежат в `/data`, подключённом к именованному тому `redis-data`. `--appendfsync always` выбран ради наглядной надёжной записи в учебном опыте; это медленнее стандартного `everysec`. Клиент ограничивает время ожидания и возвращает 503 при отказе. После восстановления Redis следующий запрос подключается снова без перезапуска app.

## Настройки

Запуск работает без `.env`. Необязательно:

```powershell
Copy-Item .env.example .env
```

`APP_PORT` меняет порт хоста (по умолчанию 18080). `REDIS_ADDR` задаётся Compose и читается приложением; это внутренний адрес, его не нужно менять при смене порта хоста. Учебная БД не публикуется на хост. Теги базовых образов взяты из примера преподавателя, зависимости Go закреплены в `go.mod`/`go.sum`; теги Docker могут обновляться со временем.

## Четыре эксперимента

Полные журналы фактических запусков находятся в [evidence](evidence/). Ниже — команды для повторения в PowerShell. Точное имя проекта и строки результатов выполненного прогона приведены в конце раздела.

### 1. Чистая копия и новый том

Команды выполняются из корня исходного репозитория. Можно клонировать локальный Git-репозиторий или URL GitLab после публикации. Имя каталога и имя проекта каждый раз должны быть новыми.

```powershell
$source = (Get-Location).Path
$project = 'practice7-clean-' + (Get-Date -Format 'yyyyMMddHHmmss')
$copy = Join-Path (Split-Path $source -Parent) $project
git clone $source $copy
Set-Location $copy
$env:APP_PORT = '18081'
docker compose -p $project up -d --build --wait
docker compose -p $project ps
$url = 'http://localhost:18081'
Invoke-RestMethod "$url/notes" | ConvertTo-Json -Compress
Invoke-RestMethod "$url/notes" -Method Post -ContentType application/json -Body '{"text":"Clean copy note"}'
Invoke-RestMethod "$url/notes" | ConvertTo-Json -Compress
```

Новое имя Compose создаёт новый том `${project}_redis-data`. Перед POST должен быть пустой массив, после — созданная заметка. Отдельный порт позволяет проводить опыт одновременно с основным проектом.

### 2. Кэш после изменения исходника

В той же чистой копии:

```powershell
docker build --progress=plain -t practice7:cache .
$path = Join-Path (Get-Location) 'main.go'
$original = [IO.File]::ReadAllBytes($path)
try {
    Add-Content main.go "`n// Source-only cache experiment"
    docker build --progress=plain -t practice7:cache .
} finally {
    [IO.File]::WriteAllBytes($path, $original)
}
```

Изменён только main.go: загрузка модулей остаётся `CACHED`, копирование кода и компиляция выполняются заново. Исходник восстанавливается побайтово.

### 3. Сохранение после пересоздания

```powershell
docker compose -p $project down
docker volume inspect "${project}_redis-data" --format '{{.Name}}'
docker compose -p $project up -d --wait
Invoke-RestMethod "$url/notes" | ConvertTo-Json -Compress
```

Та же заметка читается после создания новых контейнеров. Её сохранил том `${project}_redis-data`, смонтированный в `/data`, и AOF Redis.

### 4. Остановка БД, диагностика, восстановление

```powershell
docker compose -p $project stop redis
docker compose -p $project ps -a
curl.exe -i "$url/notes"
docker compose -p $project logs --tail=10 app redis
docker compose -p $project up -d --wait redis
curl.exe -i "$url/notes"
```

При остановленной БД ожидается 503 и ошибка Redis в логах. После восстановления — 200 и сохранённая заметка; app перезапускать не нужно. Проверка `/` не обращается к данным, поэтому для опыта нужен именно `/notes`.

Для остановки копии без удаления её тома: `docker compose -p $project down`. После ручных опытов удалите временную переменную порта командой `Remove-Item Env:APP_PORT -ErrorAction SilentlyContinue`.

### Фактический результат 13 декабря 2026 года

Финальная проверка выполнена из чистого локального Git-клона, коммит приложения `c95f7b6`, имя Compose `practice7-check-20261213153557`, порт хоста 18081. Полный вывод: [журнал](evidence/practice7-check-20261213153557.txt), [первая сборка](evidence/practice7-check-20261213153557-cache-before.txt), [сборка после правки](evidence/practice7-check-20261213153557-cache-after.txt).

Опыт 1 — обе проверки готовности успешны, новый том пуст, POST и GET работают:

```text
Volume practice7-check-20261213153557_redis-data Created
Container practice7-check-20261213153557-redis-1 Healthy
Container practice7-check-20261213153557-app-1 Healthy
{"notes":[]}
POST status: 201
{"text":"Persistent note for practice7-check-20261213153557"}
{"notes":["Persistent note for practice7-check-20261213153557"]}
```

Опыт 2 — после добавления комментария в main.go:

```text
#10 [build 4/6] RUN go mod download
#10 CACHED
#11 [build 5/6] COPY main.go ./
#11 DONE 0.3s
#12 [build 6/6] RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /notes .
#12 DONE 17.3s
```

Вход установки зависимостей не изменился, а исходник и компиляция обработаны заново. Номера шагов могут различаться между сборками.

Опыт 3 — том после `down` остался, после повторного `up` читается прежняя запись:

```text
practice7-check-20261213153557_redis-data
{"notes":["Persistent note for practice7-check-20261213153557"]}
```

Опыт 4 — остановка только Redis приводит к 503; после восстановления снова читается запись без перезапуска app:

```text
GET with Redis stopped: HTTP 503
{"error":"Database unavailable"}
Redis unavailable at redis:6379: dial tcp: lookup redis: i/o timeout
{"notes":["Persistent note for practice7-check-20261213153557"]}
Recovery HTTP 200; app container was not restarted. ALL FOUR EXPERIMENTS PASSED.
```

Точная ошибка подключения и успешное восстановление зафиксированы в полном журнале. Логи app также показывают операции `POST /notes -> 201; Redis RPUSH notes` и `GET /notes -> 200; Redis LRANGE notes`.

### Автоматическое повторение

Из основного репозитория в PowerShell 7 (`pwsh`), после коммита текущих изменений:

```powershell
pwsh -NoProfile -File scripts/experiments.ps1
```

Скрипт клонирует только закоммиченные файлы, создаёт уникальный проект и том, использует порт 18081, проверяет ответы HTTP и наличие заметки, сохраняет журналы в `evidence`. В конце останавливает копию с сохранением тома. При занятом порте можно указать `-Port 18082`. Для нового опыта всегда используется новое имя проекта.

## Публикация в GitLab

Локальный Git-репозиторий уже создан, ветка `main`. Создайте пустой проект в своём GitLab без автоматического README и скопируйте его URL. Затем:

```powershell
git remote add origin https://gitlab.com/YOUR_LOGIN/docker-practice7.git
git push -u origin main
```

Замените URL на адрес своего проекта, в том числе если у вас GitLab университета. Пароли и токены не записывайте в файлы проекта. Если репозиторий закрытый, предоставьте преподавателю доступ. Сдаётся ссылка на этот репозиторий. Перед сдачей проверьте опубликованную копию через `git clone` и команду запуска.

## Соответствие критериям

| Критерий | Где подтверждён |
|---|---|
| Две стадии и состав runtime, 2 балла | Dockerfile и объяснение выше |
| Порядок инструкций и кэш, 2 балла | Dockerfile и опыт 2 |
| Compose, сеть, пустой том, 2 балла | compose.yaml и опыт 1 |
| Сохранение и диагностика БД, 2 балла | опыты 3 и 4 |
| Воспроизводимость и защита, 2 балла | README, реальные журналы, DEFENSE.md |

Сценарий показа на 5–7 минут и вопросы — в [DEFENSE.md](DEFENSE.md).
