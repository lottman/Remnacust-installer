#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
[[ ${1:-} != @ ]] || shift
[[ ${1:-} != install ]] || shift
directory=$(mktemp -d /tmp/remnacust-install.XXXXXXXX)
trap '[[ $directory == /tmp/remnacust-install.* ]] && rm -rf -- "$directory"' EXIT
cat > "$directory/installer.sh" <<'REMNACUST_INSTALLER_PAYLOAD_V1'
#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
export PYTHONDONTWRITEBYTECODE=1
HELPER_BUNDLE_SHA256='9a7198a60f0275949c283ccd573391ca6d3f0529d9003fbb940325137887785b'
ENTRY_SCRIPT_PATH="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/${BASH_SOURCE[0]##*/}"
HELPER_ROOT='' HELPER_ENTRY='' INSTALLED_HELPER_ROOT=''

REPO=${REMNACUST_REPOSITORY:-lottman/Remnacust-installer}
ROOT=${REMNACUST_ROOT:-/opt/remnacust}
export REMNACUST_ROOT="$ROOT"
ACTION='' VERSION='' COMPONENT='' DIRECTORY='' COMPOSE_FILE='' CONTAINER=''
PAGE_ID='' PAGE_OPERATION='' PAGE_PANEL_URL='' PAGE_TOKEN_FILE=''
DOMAIN_PLAN=''
PROJECT='' DOMAIN=${REMNACUST_PANEL_DOMAIN:-} NODE_DOMAIN='' EMAIL='' PANEL_IP=''
SUBSCRIPTION_URLS=${REMNACUST_SUBSCRIPTION_URLS:-} SUBSCRIPTION_SET=false
SUBSCRIPTION_PAGE=false SUBSCRIPTION_PAGE_SET=false SUBSCRIPTION_PORT=3010 SUBSCRIPTION_IMAGE='' SUBSCRIPTION_IMAGE_VERSION=''
PANEL_NET_ADMIN=false PANEL_NET_ADMIN_SET=false
PANEL_IPV6_MODE=auto PANEL_IPV6_MODE_SET=false
NODE_NET_ADMIN=false
NODE_NET_ADMIN_ADDED=false
NODE_DOMAIN_CONFIRMED=''
NODE_SITE_MODE='' NODE_SITE_PORT='' NODE_INBOUND_PORT='' NODE_SITE_LOOPBACK=false NODE_SITE_LOOPBACK_CHOICE='' NODE_HTTP_REDIRECT=false
NODE_MIGRATION_TLS=false
NODE_CORE_REQUIRED=false
ALLOW_DISRUPTION=false
PORT='' PROXY=caddy PROXY_SET=false TLS_METHOD='' CERT_FILE='' KEY_FILE='' DNS_CREDENTIALS='' ACME_ROOT='' CERTBOT='' YES=false WORK='' SOURCE='' HELPER='' LOG=''
STATE='' DEPLOY='' CHANGED=false BACKUP='' IMAGE='' TAG='' COMPONENT_VERSION=''
DB_CHANGED=false MARZBAN_URL='' DESTINATION_URL='' INTERNAL_SQUAD='' DRY_RUN=false
REINSTALL_RECORD=''
SERVER_IPS='' HTTPS_TIMEOUT=180
QUOTA_MODE=remaining PRESERVE_SUBHASH=false
declare -a FILES=() APPS=() START_APPS=() RUNNING_APPS=() EXTRAS=()
TEAL='' PURPLE='' ROSE='' DIM='' GRAY='' RESET=''
BOLD='' ACCENT=''
OPERATION_LOG_PID='' OPERATION_STDERR='' OPERATION_STARTED=0 OPERATION_LOG_ACTIVE=false
Y_LABEL=y N_LABEL=n
if [[ -t 1 && ${TERM:-dumb} != dumb && -z ${NO_COLOR:-} ]]; then
    TEAL=$'\033[38;2;25;190;160m'; PURPLE=$'\033[38;2;167;139;250m'
    ROSE=$'\033[38;2;239;128;153m'; DIM=$'\033[2m'; RESET=$'\033[0m'
    Y_LABEL=$'\033[1;32my\033[0m'; N_LABEL=$'\033[1;31mn\033[0m'
    BOLD=$'\033[1m'
    ACCENT=$'\033[38;2;231;111;122m'
    GRAY=$'\033[38;2;128;132;142m'
    PURPLE=$ACCENT
fi
info() { printf '%s  %s%s\n' "$TEAL" "$*" "$RESET"; operation_log_event INFO "$*"; }
die() { printf '%s  Ошибка: %s%s\n' "$ROSE" "$*" "$RESET" >&2; exit 1; }
ask() { local value display_default=${3:-${2:-}}; [[ -t 0 ]] || die "Задайте параметр: $1"; IFS= read -r -p "$1${2:+ [$display_default]}: " value || return 1; value=$(trim_answer "$value"); printf '%s' "${value:-${2:-}}"; }
ask_required() {
    local value
    while true; do
        value=$(ask "$1") || return $?
        if [[ -n $value ]]; then printf '%s' "$value"; return 0; fi
        printf '  ! пустой ответ, повторите ввод\n' >&2
    done
}
ask_node_secret() {
    [[ -t 0 ]] || die 'Задайте REMNACUST_NODE_SECRET или введите ключ интерактивно'
    REMNACUST_NODE_SECRET=$(ask_required 'SECRET_KEY из панели') || return 1
    export REMNACUST_NODE_SECRET
}
trim_answer() {
    local value=$1
    value=${value#"${value%%[![:space:]]*}"}; value=${value%"${value##*[![:space:]]}"}
    printf '%s' "$value"
}
discard_pending_input() {
    [[ -t 0 ]] || return 0
    if command -v python3 >/dev/null; then
        python3 -c 'import sys,termios; termios.tcflush(sys.stdin.fileno(),termios.TCIFLUSH)' 2>/dev/null || true
    else
        local discarded attempt
        for ((attempt=0; attempt<64; attempt++)); do IFS= read -r -t .01 -N 4096 discarded || break; done
    fi
}
ask_yes_no() {
    local answer default=${2:-n} display_default=$N_LABEL
    [[ $default == y || $default == n ]] || die 'Некорректный ответ по умолчанию'
    [[ $default != y ]] || display_default=$Y_LABEL
    while true; do
        answer=$(ask "$1 $Y_LABEL/$N_LABEL" "$default" "$display_default") || return $?
        answer=$(trim_answer "$answer")
        [[ -n $answer ]] || answer=$default
        # Literal Cyrillic alternatives also work with the byte-oriented C locale.
        case "${answer,,}" in
            y|yes|д|Д|да|Да|дА|ДА) printf yes; return 0;;
            n|no|н|Н|нет|Нет|нЕт|неТ|НЕт|НеТ|нЕТ|НЕТ) printf no; return 0;;
            *) printf '  Введите %s/%s.\n' "$Y_LABEL" "$N_LABEL" >&2; discard_pending_input;;
        esac
    done
}
ask_confirmed_domain() {
    local title=$1 value=${2:-} answer
    while true; do
        [[ -n $value ]] || value=$(ask_required "$title") || return $?
        value=$(trim_answer "$value")
        if ! helper validate --domain "$value" >/dev/null; then
            [[ -t 0 ]] && ! $YES || return 1
            value=''; continue
        fi
        if [[ -t 0 ]] && ! $YES; then
            answer=$(ask_yes_no "Использовать домен $value?" y) || return $?
            if [[ $answer != yes ]]; then value=''; continue; fi
        fi
        printf '%s' "${value,,}"; return 0
    done
}
ask_menu_choice() {
    local answer maximum=$1
    while true; do
        answer=$(ask 'Действие') || return $?
        answer=$(trim_answer "$answer")
        if [[ $answer =~ ^[0-9]{1,2}$ ]] && ((10#$answer<=maximum)); then printf '%s' "$((10#$answer))"; return 0; fi
        printf '  Выберите номер от 0 до %s.\n' "$maximum" >&2
        discard_pending_input
    done
}
valid_version() { [[ $1 == latest || $1 =~ ^v?[0-9]+\.[0-9]+\.[0-9]+(-[A-Za-z0-9]+([.-][A-Za-z0-9]+)*)?$ ]]; }
download() { curl --fail --show-error --silent --location --retry 3 --connect-timeout 15 --max-time 600 --proto '=https' --proto-redir '=https' --tlsv1.2 "$1" -o "$2"; }
usage() {
    cat <<'HELP'
Remnacust · installer.sh
  sudo bash installer.sh
  sudo bash installer.sh COMMAND [--version latest|1.2.24] [--yes]

  install-panel             Установить панель: Docker, БД, кеш, HTTPS
  normalize-layout          Постоянный каталог панели/ноды (--component panel|node)
  cleanup-backups           Убрать старые копии конфигов в backups (все компоненты)
  install-subscription-page Установить страницу подписки
  upgrade-subscription-page Обновить выбранную страницу подписки
  manage-subscription-page  Список, запуск, остановка или перезапуск страниц
  configure-subscription-page Сменить панель и API-токен выбранной страницы
  manage-panel | manage-node Меню управления установленной панелью или нодой
  change-domain             Сменить домен --component panel|node|subscription-page
  show-config               Показать адреса и пути настроек без секретов
  install-node              Установить ноду и Xray; TLS/XHTTP по желанию
  upgrade-panel             Все процессы панели; БД и настройки сохраняются
  upgrade-node              Полное обновление ноды и встроенного Xray
  uninstall-panel           Удалить контейнеры панели; сохранить данные и копии
  uninstall-node            Удалить контейнеры ноды; сохранить конфигурацию
  uninstall-subscription-page Удалить выбранную страницу; сохранить настройки и данные
  migrate-remnawave-panel    Переход существующей панели на Remnacust
  migrate-remnawave-node     Переход существующей ноды на Remnacust
  migrate-remnawave-subscription-page Перенос страницы подписки с сохранением настроек
  migrate-marzban-panel      Перенос пользователей Marzban через API
  --check-release           Скачать и проверить выпуск без установки
  status                    Состояние установленных компонентов
  check-panel               Проверить DNS и HTTPS без изменения установки
  logs                      Журнал приложения, последние 100 строк
  start | stop | restart    Управление процессами приложения
  backup-panel              Копия БД и конфигурации панели
  restore-panel             Данные и ключи из копии; текущая версия сохраняется
  renew-node-certificate    Копирование обновлённого TLS и перезапуск ноды
  configure-node-site       Случайный новый сайт selfsteal; прежний сохраняется в копии
  renew-panel-certificate   Копирование обновлённого TLS и reload Caddy
  --help, -h                Эта справка

  --page-id ID              ID зарегистрированной страницы (из списка)
  --page-operation ACTION   list, status, logs, start, stop или restart
  --panel-url URL           HTTPS панели; auto для панели на этом сервере
  --panel-token-file FILE   Файл API-токена страницы с правами 0600
  --component COMPONENT    panel, node или subscription-page для управления
  --directory PATH          Каталог существующей установки
  --compose-file PATH       Основной Compose-файл при миграции
  --panel-ipv6 MODE         IPv6 egress панели: auto (по умолчанию), on или off
  --container NAME          Контейнер приложения при миграции
  --project-name NAME       Имя новой установки Compose
  --domain DOMAIN           Домен установки / новый домен для change-domain
  --net-admin               Добавить NET_ADMIN новой панели или устанавливаемой/обновляемой ноде
  --node-site-mode          standalone (отдельный HTTPS) или selfsteal (локальный HTTPS за Xray)
  --node-site-port          Порт отдельного HTTPS-сайта (по умолчанию 443)
  --node-inbound-port       Порт входа Xray для настройки профиля панели (по умолчанию 8443)
  --no-net-admin            Новая панель/нода без NET_ADMIN; при обновлении включённое право сохраняется
  --subscription-urls URLS  Один или два адреса сайта подписки через запятую; первый — основной
  --subscription-page       Установить сайт подписки / перенести найденный при миграции
  --no-subscription-page    Не устанавливать / не переносить существующий сайт подписки
  --subscription-port PORT Порт сайта на loopback для вашего reverse proxy (3010)
  --server-ip IP[,IP]        Публичные IP сервера для проверки A/AAAA (NAT)
  --port PORT               Порт панели на loopback / API ноды
  --proxy caddy|existing    Новый Caddy (по умолчанию) / собственный proxy
  --node-domain DOMAIN      TLS и Nginx для XHTTP/self-steal при установке или переносе ноды
  --email EMAIL             Email для регистрации ACME (панель и нода)
  --tls-method METHOD       auto (Caddy), http (нода), cloudflare, gcore, existing
  --cert-file PATH          Готовый fullchain.pem для --tls-method existing
  --key-file PATH           Его приватный ключ privkey.pem
  --dns-credentials PATH    Закрытый INI-файл выбранного DNS-провайдера
  --panel-ip IP[/CIDR]      Разрешить обычный ping ноды только с этого адреса. Порты не фильтруются
  --backup PATH             Каталог копии для restore-panel
  --yes                     Пропустить подтверждение выбранного действия
  --allow-disruption        upgrade-panel: пропустить диагностику автономности нод
  --source-url URL          Адрес Marzban для переноса
  --destination-url URL     Адрес уже установленной панели Remnacust
  --internal-squad UUID     Внутренний сквад для перенесённых пользователей
  --quota-mode remaining|total  Остаток квоты / полная квота (см. README)
  --dry-run                 Отчёт Marzban без записи пользователей
  --preserve-subhash        Перенос короткого токена подписки, если совместим

Версия запрашивается перед установкой/обновлением/миграцией; Enter = latest.
Подтверждение: y/n; Enter = n. Регистр и пробелы не важны.
На сервере с установленным комплектом обновляйте ОС и Docker отдельно. Новая установка на пустом сервере выполняет apt update -y и apt upgrade -y.
Продолжение APT подтверждается автоматически. На вопросы настройки пакетов отвечайте в SSH-терминале.
Без терминала изменение пакетов требует SSH; --yes не выбирает настройки пакетов.
Справка, меню, выход и --dry-run пакеты не изменяют. Автоматической перезагрузки сервера нет.
После удаления доступна только новая установка через install-panel/install-node.
Установка и обновление: Ubuntu 22.04 / 24.04 / 26.04 LTS, Debian 12 / 13; amd64 / arm64.
SECRET_KEY виден при вводе или задаётся через REMNACUST_NODE_SECRET. В журналы он не записывается.
Существующие APP_SECRET, SECRET_KEY, БД, сети и тома не пересоздаются.
Если панель подключена к нескольким сетям Docker, сеть БД выбирается по DATABASE_URL и работающему контейнеру базы. Для внешней БД без Docker-алиаса укажите REMNACUST_DATABASE_NETWORK; сеть должна быть подключена к панели.
Новая панель: REMNACUST_BACKUP_PASSWORD задаёт пароль копий (16–256 ASCII без пробелов).
Без него установщик спрашивает пароль; Enter или запуск без терминала создаёт его.
Пароль сохраняется в закрытом backup-password.txt и показывается после установки.
HELP
}
show_menu() {
    local panel_note='' node_note='' panel_upgrade='Не установлена' node_upgrade='Не установлена' page_upgrade='Не установлена'
    local panel_available=false node_available=false page_available=false panel_install=true node_install=true service_available=false service_note='Компоненты не установлены'
    if component_installed panel; then panel_available=true; panel_install=false; panel_note='Уже установлена. Обновить: пункт 4; удалить: пункт 15.'; panel_upgrade=''; fi
    if component_installed node; then node_available=true; node_install=false; node_note='Уже установлена. Обновить: пункт 5; удалить: пункт 16.'; node_upgrade=''; fi
    if subscription_page_installed; then page_available=true; page_upgrade=''; fi
    if $panel_available || $node_available || $page_available; then service_available=true; service_note=''; fi
    terminal_banner
    terminal_server_card
    terminal_section 'Установка'
    terminal_action 1 'Установить панель' install-panel "$panel_note" "$panel_install"
    terminal_action 2 'Установить ноду и Xray' install-node "$node_note" "$node_install"
    terminal_action 3 'Установить страницу подписки' install-subscription-page
    terminal_section 'Обновление'
    terminal_action 4 'Обновить панель' upgrade-panel "$panel_upgrade" "$panel_available"
    terminal_action 5 'Обновить ноду и Xray' upgrade-node "$node_upgrade" "$node_available"
    terminal_action 6 'Обновить страницу подписки' upgrade-subscription-page "$page_upgrade" "$page_available"
    terminal_section 'Перенос'
    terminal_action 7 'Панель из Remnawave' migrate-remnawave-panel
    terminal_action 8 'Нода из Remnawave' migrate-remnawave-node
    terminal_action 9 'Пользователи из Marzban' migrate-marzban-panel
    terminal_action 10 'Страница подписки из Remnawave' migrate-remnawave-subscription-page
    terminal_section 'Обслуживание'
    terminal_action 11 'Проверить выпуск' --check-release
    terminal_action 12 'Состояние компонентов' status
    terminal_action 13 'Управление компонентами' ''
    terminal_action 14 'Логи, запуск и резервные копии' '' "$service_note" "$service_available"
    terminal_section 'Удаление'
    terminal_text 'Данные, тома, настройки и резервные копии сохраняются.' '      ' '      ' "$DIM"
    terminal_action 15 'Удалить панель' uninstall-panel "$panel_upgrade" "$panel_available"
    terminal_action 16 'Удалить ноду' uninstall-node "$node_upgrade" "$node_available"
    terminal_action 17 'Удалить страницу подписки' uninstall-subscription-page "$page_upgrade" "$page_available"
    terminal_rule
    terminal_action 0 Выход ''
    printf '\n'
}
terminal_width() {
    local width=${COLUMNS:-}
    [[ $width =~ ^[0-9]{1,3}$ ]] || width=$(tput cols 2>/dev/null || printf 80)
    [[ $width =~ ^[0-9]{1,3}$ ]] || width=80
    ((width < 24)) && width=24
    ((width > 88)) && width=88
    printf '%s' "$width"
}
terminal_rule() {
    local width; width=$(terminal_width)
    printf '  %s' "$DIM"
    printf '%*s' "$((width-4))" '' | tr ' ' '-'
    printf '%s\n' "$RESET"
}
terminal_section() {
    printf '\n'
    terminal_text "$1" '  ' '  ' "$BOLD"
    terminal_rule
}
terminal_banner() {
    printf '\n  %s▂▄▆█▆▄▂%s  %sREMNACUST%s\n' "$ACCENT" "$RESET" "$BOLD" "$RESET"
    terminal_text 'Установка и обслуживание' '  ' '  ' "$DIM"
}
terminal_text() {
    local LC_ALL=C.UTF-8
    local text prefix=${2:-'  '} continuation=${3:-${2:-'  '}} color=${4:-} width available line
    text=$(printf '%s' "$1" | LC_ALL=C tr -d '\000-\037\177')
    width=$(terminal_width)
    while [[ -n $text ]]; do
        available=$((width-${#prefix}))
        ((available > 0)) || available=1
        if ((${#text} > available)); then
            line=${text:0:available}
            if [[ $line == *' '* ]]; then line=${line% *}; fi
        else line=$text; fi
        printf '%s%s%s%s\n' "$prefix" "$color" "$line" "$RESET"
        text=${text:${#line}}
        text=${text#"${text%%[![:space:]]*}"}
        prefix=$continuation
    done
}
terminal_value() {
    local LC_ALL=C.UTF-8
    local padding prefix
    if (($(terminal_width) >= 64)); then
        padding=$((14-${#1})); ((padding > 0)) || padding=1
        printf -v prefix '  %s%*s' "$1" "$padding" ''
        terminal_text "$2" "$prefix" '                ' "$BOLD"
    else
        terminal_text "$1: $2" '  ' '    '
    fi
}
terminal_server_card() {
    local system='Linux' memory='—' available='—' panel='не установлена' node='не установлена'
    [[ ! -r /etc/os-release ]] || system=$(sed -n 's/^PRETTY_NAME="\(.*\)"$/\1/p' /etc/os-release)
    [[ ! -r /proc/meminfo ]] || read -r memory available < <(awk '/^MemTotal:/ {total=$2} /^MemAvailable:/ {available=$2} END {printf "%.1f %.1f\n",total/1048576,available/1048576}' /proc/meminfo)
    component_installed panel && panel='установлена'
    component_installed node && node='установлена'
    printf '\n'
    terminal_value 'Система' "$system"
    terminal_value 'Архитектура' "$(uname -m) · $(uname -r)"
    terminal_value 'Память' "$memory GiB · доступно $available GiB"
    terminal_value 'Панель' "$panel"
    terminal_value 'Нода' "$node"
}
terminal_action() {
    local LC_ALL=C.UTF-8
    local number=$1 title=$2 command=${3:-} note=${4:-} available=${5:-true} number_color=$ACCENT padding width first remaining command_prefix='      '
    [[ $available != false ]] || number_color=$GRAY
    width=$(terminal_width)
    if ((width >= 74)); then
        padding=$((30-${#title})); ((padding > 0)) || padding=1
        printf '  %s%2s%s  %s%s%s' "$number_color" "$number" "$RESET" "$BOLD" "$title" "$RESET"
        [[ -z $command ]] || printf '%*s%s%s%s' "$padding" '' "$DIM" "$command" "$RESET"
        printf '\n'
    else
        first=$title
        if ((${#title} > width-6)); then
            first=${title:0:width-6}
            [[ $first != *' '* ]] || first=${first% *}
        fi
        printf '  %s%2s%s  %s%s%s\n' "$number_color" "$number" "$RESET" "$BOLD" "$first" "$RESET"
        remaining=${title:${#first}}; remaining=${remaining#"${remaining%%[![:space:]]*}"}
        [[ -z $remaining ]] || terminal_text "$remaining" '      ' '      ' "$BOLD"
        ((width >= 32)) || command_prefix='  '
        [[ -z $command ]] || terminal_text "$command" "$command_prefix" "$command_prefix" "$DIM"
    fi
    [[ -z $note ]] || terminal_text "$note" '      ' '      ' "$DIM"
}
parse_args() {
    while (($#)); do
        case "$1" in
            manage-panel|manage-node|configure-node-site|change-domain|show-config|install-subscription-page|upgrade-subscription-page|uninstall-subscription-page|manage-subscription-page|configure-subscription-page|normalize-layout|cleanup-backups|install-panel|install-node|upgrade-panel|upgrade-node|uninstall-panel|uninstall-node|migrate-remnawave-panel|migrate-remnawave-node|migrate-remnawave-subscription-page|migrate-marzban-panel|--check-release|status|check-panel|logs|start|stop|restart|backup-panel|restore-panel|renew-node-certificate|renew-panel-certificate)
                [[ -z $ACTION ]] || die 'Укажите одно действие'; ACTION=$1 ;;
            --panel-ipv6|--node-site-mode|--node-site-port|--node-inbound-port|--page-id|--page-operation|--panel-url|--panel-token-file|--version|--component|--directory|--compose-file|--container|--project-name|--domain|--subscription-urls|--subscription-port|--server-ip|--port|--proxy|--node-domain|--email|--tls-method|--cert-file|--key-file|--dns-credentials|--panel-ip|--backup|--source-url|--destination-url|--internal-squad|--quota-mode)
                (($#>=2)) && [[ -n $2 && $2 != --* ]] || die "Нужно значение после $1"
                case "$1" in
                    --panel-ipv6) PANEL_IPV6_MODE=$2; PANEL_IPV6_MODE_SET=true;;
                    --node-site-mode) NODE_SITE_MODE=$2;; --node-site-port) NODE_SITE_PORT=$2;; --node-inbound-port) NODE_INBOUND_PORT=$2;;
                    --page-id) PAGE_ID=$2;; --page-operation) PAGE_OPERATION=$2;; --panel-url) PAGE_PANEL_URL=$2;; --panel-token-file) PAGE_TOKEN_FILE=$2;;
                    --version) VERSION=$2;; --component) COMPONENT=$2;; --directory) DIRECTORY=$2;; --compose-file) COMPOSE_FILE=$2;;
                    --container) CONTAINER=$2;; --project-name) PROJECT=$2;; --domain) DOMAIN=$2;; --port) PORT=$2;; --proxy) PROXY=$2; PROXY_SET=true;;
                    --subscription-urls) SUBSCRIPTION_URLS=$2; SUBSCRIPTION_SET=true;;
                    --subscription-port) SUBSCRIPTION_PORT=$2; SUBSCRIPTION_SET=true;;
                    --server-ip) SERVER_IPS=$2;;
                    --node-domain) NODE_DOMAIN=$2;; --email) EMAIL=$2;; --tls-method) TLS_METHOD=$2;; --cert-file) CERT_FILE=$2;; --key-file) KEY_FILE=$2;; --dns-credentials) DNS_CREDENTIALS=$2;; --panel-ip) PANEL_IP=$2;; --backup) BACKUP=$2;;
                    --source-url) MARZBAN_URL=$2;; --destination-url) DESTINATION_URL=$2;; --internal-squad) INTERNAL_SQUAD=$2;; --quota-mode) QUOTA_MODE=$2;;
                esac; shift ;;
            --subscription-page|--no-subscription-page)
                $SUBSCRIPTION_PAGE_SET && die 'Выберите один вариант установки сайта подписки'
                SUBSCRIPTION_PAGE_SET=true; [[ $1 != --subscription-page ]] || SUBSCRIPTION_PAGE=true;;
            --net-admin|--no-net-admin)
                $PANEL_NET_ADMIN_SET && die 'Выберите один вариант NET_ADMIN для панели'
                PANEL_NET_ADMIN_SET=true; [[ $1 != --net-admin ]] || PANEL_NET_ADMIN=true;;
            --allow-disruption) ALLOW_DISRUPTION=true;;
            --yes) YES=true;; --dry-run) DRY_RUN=true;; --preserve-subhash) PRESERVE_SUBHASH=true;;
            --help|-h) usage; return 10;; *) die "Неизвестная команда или параметр: $1";;
        esac; shift
    done
    [[ $REPO =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die 'Некорректный REMNACUST_REPOSITORY'
    [[ $ROOT == /* && $ROOT != / && $ROOT != /opt && $ROOT != /usr ]] || die 'Некорректный корневой каталог'
    [[ -z $VERSION ]] || valid_version "$VERSION" || die 'Версия: latest или SemVer'
    [[ -z $COMPONENT || $COMPONENT == panel || $COMPONENT == node || $COMPONENT == subscription-page ]] || die 'Компонент: panel, node или subscription-page'
    if [[ $COMPONENT == subscription-page ]]; then
        case "$ACTION" in status|logs|start|stop|restart|show-config|change-domain|cleanup-backups|*subscription-page) ;; *) die 'Этот компонент доступен только в командах управления страницами';; esac
    fi
    [[ $PROXY == caddy || $PROXY == existing ]] || die 'Proxy: caddy или existing'
    [[ $PANEL_IPV6_MODE == auto || $PANEL_IPV6_MODE == on || $PANEL_IPV6_MODE == off ]] || die 'IPv6: auto, on или off'
    [[ $PANEL_IPV6_MODE_SET == false || -z $ACTION || $ACTION == install-panel || $ACTION == upgrade-panel || $ACTION == migrate-remnawave-panel ]] || die '--panel-ipv6 доступен для установки, обновления и переноса панели'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == install-subscription-page || $SUBSCRIPTION_SET == false ]] || die '--subscription-urls доступен для новой панели; обновление сохраняет существующие адреса подписки'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == upgrade-panel || $ACTION == migrate-remnawave-panel || $SUBSCRIPTION_PAGE_SET == false ]] || die 'Установка сайта подписки доступна для новой панели или миграции Remnawave'
    [[ -z $ACTION || $ACTION == install-panel || $ACTION == install-node || $ACTION == upgrade-node || $ACTION == migrate-remnawave-node || $PANEL_NET_ADMIN_SET == false ]] || die '--net-admin/--no-net-admin доступны для новой панели, установки, переноса или обновления ноды'
    [[ -z $TLS_METHOD || $TLS_METHOD =~ ^(auto|http|cloudflare|gcore|existing)$ ]] || die 'Способ TLS: auto, http, cloudflare, gcore или existing'
    [[ -z $NODE_SITE_MODE || $NODE_SITE_MODE == selfsteal || $NODE_SITE_MODE == standalone ]] || die 'Режим сайта: selfsteal или standalone'
    local website_port
    for website_port in "${NODE_SITE_PORT:-443}" "${NODE_INBOUND_PORT:-8443}"; do
        [[ $website_port =~ ^[0-9]{1,5}$ ]] && ((10#$website_port >= 1 && 10#$website_port <= 65535)) || die 'Порт должен быть от 1 до 65535'
    done
    [[ -z $NODE_SITE_MODE$NODE_SITE_PORT$NODE_INBOUND_PORT || $ACTION == install-node || $ACTION == migrate-remnawave-node || ( $ACTION == change-domain && $COMPONENT == node ) ]] || die 'Параметры сайта ноды доступны при установке, переносе и смене домена ноды'
    [[ $ACTION == install-* || $ACTION == migrate-remnawave-node || $ACTION == change-domain || -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_DOMAIN ]] || die 'Параметры TLS доступны при установке, переносе ноды и смене домена; обновление сохраняет ваш proxy и сертификаты'
    [[ $QUOTA_MODE == remaining || $QUOTA_MODE == total ]] || die 'Quota: remaining или total'
    [[ $ALLOW_DISRUPTION == false || $ACTION == upgrade-panel ]] || die '--allow-disruption доступен только для upgrade-panel'
    if [[ $ACTION != migrate-marzban-panel ]] && { $DRY_RUN || $PRESERVE_SUBHASH || [[ -n $MARZBAN_URL$DESTINATION_URL$INTERNAL_SQUAD ]]; }; then die 'Параметры Marzban предназначены только для migrate-marzban-panel'; fi
}
subscription_page_installed() {
    if command -v python3 >/dev/null && python3 - "$ROOT" <<'PY'
import json,sys
from pathlib import Path
root=Path(sys.argv[1])
def load(path):
    try:
        if path.is_symlink() or not path.is_file() or path.stat().st_size>1024*1024:return {}
        value=json.loads(path.read_text())
        return value if isinstance(value,dict) else {}
    except (OSError,ValueError):return {}
def present(item):
    try:
        directory=Path(item.get('directory',''))
        files=item.get('composeFiles',[])
        return not item.get('uninstalled') and directory.is_absolute() and directory.is_dir() and not directory.is_symlink() and isinstance(files,list) and bool(files) and all(isinstance(value,str) and (path:=directory/value).is_file() and not path.is_symlink() for value in files)
    except (OSError,TypeError,ValueError):return False
try:
    folder=root/'registry/subscription-pages'
    if not folder.is_symlink():
        for path in folder.glob('*.json'):
            if present(load(path)):raise SystemExit(0)
    panel=load(root/'registry/panel.json')
    if not panel.get('uninstalled'):
        if panel.get('subscriptionPage') and present(panel):raise SystemExit(0)
        migrated=panel.get('subscriptionMigration')
        if isinstance(migrated,dict) and present(migrated):raise SystemExit(0)
except (OSError,TypeError,ValueError):pass
raise SystemExit(1)
PY
    then return 0; fi
    command -v docker >/dev/null || return 1
    local image rows
    rows=$(docker ps --all --format '{{.Image}}' 2>/dev/null) || return 1
    while IFS= read -r image; do
        case "${image%%@*}" in
            ghcr.io/lottman/remnacust-subscription-page|ghcr.io/lottman/remnacust-subscription-page:*|remnawave/subscription-page|remnawave/subscription-page:*|docker.io/remnawave/subscription-page|docker.io/remnawave/subscription-page:*|ghcr.io/remnawave/subscription-page|ghcr.io/remnawave/subscription-page:*) return 0;;
        esac
    done <<< "$rows"
    return 1
}
component_installed() {
    local component=$1 directory="$ROOT/$1" registry="$ROOT/registry/$1.json" file
    if [[ -f $registry && ! -L $registry ]] && command -v python3 >/dev/null; then
        directory=$(python3 - "$registry" "$component" <<'PY'
import json,sys
try:
    state=json.load(open(sys.argv[1]))
    if state.get('component')!=sys.argv[2] or state.get('uninstalled'): raise SystemExit(1)
    print(state['directory'])
except (OSError,ValueError,KeyError,TypeError): raise SystemExit(1)
PY
        ) || directory="$ROOT/$component"
    fi
    [[ -z $DIRECTORY || $COMPONENT != "$component" ]] || directory=$DIRECTORY
    if ! retired_installation "$component" && [[ ! -f $directory/.remnacust-uninstalled && -d $directory && ! -L $directory ]]; then
        for file in compose.json compose.yml compose.yaml docker-compose.yml docker-compose.yaml Dockerfile; do
            [[ ! -f $directory/$file || -L $directory/$file ]] || return 0
        done
    fi
    [[ -n $(component_containers "$component") || -n $(component_project_containers "$component") ]]
}
component_containers() {
    # Also find installations made before the registry existed, including stopped containers.
    command -v docker >/dev/null || return 0
    local component=$1 main=remnawave project="${PROJECT:-remnacust-$1}" rows id name image
    [[ $component != node ]] || main=remnanode
    rows=$(docker ps --all --filter "label=com.docker.compose.service=$main" --format '{{.ID}}|{{.Label "com.docker.compose.project"}}|{{.Image}}' 2>/dev/null) || return 0
    while IFS='|' read -r id name image; do
        [[ -n $id ]] || continue
        if [[ $name == "$project" || $image == *remnacust-"$component"* ]]; then printf '%s\n' "$id"; fi
    done <<< "$rows"
}
component_project_containers() {
    command -v docker >/dev/null || return 0
    docker ps --all --quiet --filter "label=com.docker.compose.project=${PROJECT:-remnacust-$1}" 2>/dev/null || true
    docker ps --all --quiet --filter "label=io.remnacust.installer-managed=$1" 2>/dev/null || true
}
assert_fresh_target() {
    local directory="${DIRECTORY:-$ROOT/$COMPONENT}" project="${PROJECT:-remnacust-$COMPONENT}" existing
    component_installed "$COMPONENT" && die "$COMPONENT уже установлен (в том числе остановленные контейнеры). Используйте upgrade-$COMPONENT; для старой установки укажите --directory или --container."
    if [[ -e $ROOT/registry/$COMPONENT.json || -L $ROOT/registry/$COMPONENT.json ]]; then
        retired_installation "$COMPONENT" || die 'Найдена запись установки, но её файлы недоступны. Проверьте каталог; новая установка поверх неё не выполняется.'
    fi
    [[ $directory == /* && $directory != / && ! -L $directory ]] || die 'Укажите безопасный абсолютный каталог'
    if [[ -d $directory && -n $(find "$directory" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
        if [[ -n $DIRECTORY ]] || ! retired_installation "$COMPONENT"; then
            die "Каталог $directory не пуст. Используйте upgrade/migrate или другой --directory."
        fi
    fi
    if command -v docker >/dev/null; then
        existing=$(docker ps --all --filter "label=com.docker.compose.project=$project" --format '{{.Names}} · {{.Label "com.docker.compose.project.working_dir"}}' 2>/dev/null) || die 'Не удалось проверить контейнеры: Docker daemon недоступен. Запустите Docker и повторите проверку.'
        [[ -z $existing ]] || die "Проект $project уже существует: $existing. Используйте upgrade/migrate с --directory."
    fi
}
retired_installation() {
    [[ -f $ROOT/registry/$1.json && ! -L $ROOT/registry/$1.json ]] || return 1
    command -v python3 >/dev/null || return 1
    python3 - "$ROOT/registry/$1.json" "$1" <<'PY'
import json,sys
try:
    s=json.load(open(sys.argv[1]))
    raise SystemExit(0 if isinstance(s,dict) and s.get('component')==sys.argv[2] and s.get('uninstalled') is True else 1)
except (OSError,ValueError,TypeError):raise SystemExit(1)
PY
}
assert_not_uninstalled() {
    case "$ACTION" in start|restart|restore-panel)
        if retired_installation "$COMPONENT" || [[ -n $DIRECTORY && -f $DIRECTORY/.remnacust-uninstalled || -n $DEPLOY && -f $DEPLOY/.remnacust-uninstalled ]]; then
            die "$COMPONENT удалён. Доступна только новая установка: remnacust install-$COMPONENT. Прежние данные сохраняются."
        fi;;
    esac
}
project_has_volumes() {
    docker volume ls --quiet > "$WORK/existing-volumes" || die 'Не удалось проверить тома: Docker недоступен'
    python3 - "$WORK/existing-volumes" "$1" <<'PY'
import sys
raise SystemExit(0 if any(n.startswith(sys.argv[2]+'_') for n in open(sys.argv[1]).read().splitlines()) else 1)
PY
}
select_fresh_target() {
    local stamp project="${PROJECT:-remnacust-$COMPONENT}" collision=false
    stamp="$(date -u +%Y%m%d%H%M%S)-$$"
    REINSTALL_RECORD=''
    if retired_installation "$COMPONENT"; then
        REINSTALL_RECORD="$WORK/retired-registry.json"
        install -m 0600 "$ROOT/registry/$COMPONENT.json" "$REINSTALL_RECORD"
        [[ -n $PROJECT ]] || project="remnacust-$COMPONENT-$stamp"
        [[ -n $DIRECTORY ]] || DIRECTORY="$ROOT/$COMPONENT"
        if [[ -d $DIRECTORY && -n $(find "$DIRECTORY" -mindepth 1 -maxdepth 1 -print -quit) ]]; then
            python3 - "$DIRECTORY" <<'PY'
import json,subprocess,sys
directory=sys.argv[1]
ids=subprocess.run(['docker','ps','--all','--quiet'],capture_output=True,text=True,check=True).stdout.split()
containers=json.loads(subprocess.run(['docker','inspect',*ids],capture_output=True,text=True,check=True).stdout) if ids else []
for item in containers:
 labels=item.get('Config',{}).get('Labels') or {}
 paths=[labels.get('com.docker.compose.project.working_dir',''),*labels.get('com.docker.compose.project.config_files','').split(','),*[mount.get('Source','') for mount in item.get('Mounts',[])]]
 if any(path==directory or path.startswith(directory+'/') for path in paths):raise SystemExit('Каталог используется другим контейнером; новая установка остановлена без переноса файлов')
PY
            local retired_path="$ROOT/backups/reinstalled-$COMPONENT-$stamp"
            mkdir -p "$ROOT/backups"
            mv -- "$DIRECTORY" "$retired_path"
            info "Файлы удалённой установки сохранены: $retired_path"
        fi
        info 'Рабочий каталог постоянный; прежние данные находятся в backups и сохранённых томах.'
    fi
    if project_has_volumes "$project"; then collision=true; fi
    if $collision; then
        [[ -z $PROJECT ]] || die "Тома проекта $PROJECT уже существуют. Для новой установки укажите другое --project-name; прежние данные сохраняются."
        project="remnacust-$COMPONENT-$stamp"
        [[ -n $DIRECTORY ]] || DIRECTORY="$ROOT/$COMPONENT"
        info 'Прежние тома сохраняются; для новой установки выбран отдельный проект Docker.'
    fi
    PROJECT=$project
    info "Каталог: ${DIRECTORY:-$ROOT/$COMPONENT} · проект: $PROJECT"
}
archive_retired_registry() {
    [[ -n $REINSTALL_RECORD ]] || return 0
    local snapshot="$ROOT/backups/reinstall-$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    cmp -- "$REINSTALL_RECORD" "$ROOT/registry/$COMPONENT.json" >/dev/null || die 'Запись прежней установки изменилась; повторите установку'
    install -d -m 0700 "$snapshot"
    install -m 0600 "$REINSTALL_RECORD" "$snapshot/registry.json"
    info "Параметры прежней установки сохранены: $snapshot/registry.json"
}
confirm() {
    $YES && return 0
    local answer
    answer=$(ask_yes_no "$1. Продолжить?") || exit 1
    [[ $answer == yes ]] || { info 'Действие отменено'; exit 0; }
}
cleanup() {
    local result=0
    if [[ -n ${DOMAIN_PLAN:-} && -f $DOMAIN_PLAN && -n ${HELPER_ROOT:-} ]]; then
        python3 -I "$HELPER_ROOT/management.py" rollback --root "$ROOT" --plan "$DOMAIN_PLAN" || { result=$?; printf '  Не удалось завершить откат. План восстановления: %s\n' "$DOMAIN_PLAN" >&2; }
    fi
    if [[ -n $WORK && -f $WORK/.installer-owned ]]; then rm -rf -- "$WORK" || result=$?; fi
    return "$result"
}
operation_log_event() {
    $OPERATION_LOG_ACTIVE || return 0
    printf '[%s] %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "${2:-}" >> "$LOG"
}
operation_interrupted() {
    local signal=$1 result=$2
    operation_log_event INTERRUPTED "signal=$signal"
    if $CHANGED && [[ -n $BACKUP ]]; then recover "$result"; fi
    exit "$result"
}
operation_log_error() {
    local result=$1 line=$2 context=$3
    operation_log_event ERROR "exit=$result line=$line functions=$context"
    return "$result"
}
operation_log_finish() {
    local result=$1 cleanup_status=0
    trap - EXIT ERR INT TERM HUP
    set +e
    cleanup || cleanup_status=$?
    ((result != 0 || cleanup_status == 0)) || result=$cleanup_status
    if $OPERATION_LOG_ACTIVE; then
        operation_log_event FINISH "action=$ACTION exit=$result elapsed=$((SECONDS-OPERATION_STARTED))s"
        if [[ -n $OPERATION_STDERR ]]; then exec 2>&"$OPERATION_STDERR"; exec {OPERATION_STDERR}>&-; fi
        [[ -z $OPERATION_LOG_PID ]] || wait "$OPERATION_LOG_PID"
        if ((result)); then printf '\n  Действие не завершено (код %s). Подробный журнал: %s\n  Просмотр: sudo less -- %q\n' "$result" "$LOG" "$LOG" >&2
        else printf '  Подробный журнал: %s (будет заменён при следующем действии).\n' "$LOG"; fi
    fi
    exit "$result"
}
start_operation_log() {
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Нужен root на Linux'
    [[ ! -L $ROOT && ! -L $ROOT/logs ]] || die 'Каталог журнала не может быть символической ссылкой'
    install -d -m 0700 "$ROOT/logs"
    command -v flock >/dev/null || die 'Нужен util-linux (flock)'
    [[ ! -L $ROOT/logs/.operation.lock ]] || die 'Некорректный файл блокировки журнала'
    exec 8>"$ROOT/logs/.operation.lock"
    flock -n 8 || die 'Другое действие ещё выполняется; предыдущий журнал сохранён'
    local created kind=${COMPONENT:-maintenance}
    case "$ACTION" in
        *subscription-page) kind=subscription-page;;
        *panel|renew-panel-certificate) kind=panel;;
        *node|renew-node-certificate|configure-node-site) kind=node;;
    esac
    case "$ACTION" in status|logs|show-config|check-panel|--check-release) kind=diagnostics;; esac
    case "$kind" in panel|node|subscription-page|maintenance|diagnostics) ;; *) die 'Некорректный компонент журнала';; esac
    created=$(mktemp "$ROOT/logs/.installer-log.XXXXXXXX")
    chmod 0600 "$created"
    LOG="$ROOT/logs/installer-$kind.log"
    mv -fT -- "$created" "$LOG"
    OPERATION_LOG_ACTIVE=true; OPERATION_STARTED=$SECONDS
    trap 'operation_log_finish "$?"' EXIT
    trap 'operation_log_error "$?" "$LINENO" "${FUNCNAME[*]}"' ERR
    trap 'operation_interrupted INT 130' INT
    trap 'operation_interrupted TERM 143' TERM
    trap 'operation_interrupted HUP 129' HUP
    operation_log_event START "action=$ACTION requested=${VERSION:-latest} architecture=$(uname -m) kernel=$(uname -r)"
    printf '  Подробный журнал: %s\n' "$LOG"
    exec {OPERATION_STDERR}>&2
    exec 2> >(tee -a -- "$LOG" >&"$OPERATION_STDERR")
    OPERATION_LOG_PID=$!
}
report_update_progress() {
    [[ -n ${REMNACUST_UPDATE_JOB:-} && -n ${HELPER_ROOT:-} ]] || return 0
    python3 "$HELPER_ROOT/update-agent.py" --root "$ROOT" progress --job "$REMNACUST_UPDATE_JOB" \
        --stage "$1" --label "$2" --event "$3" >> "$LOG" 2>&1 || true
}
step() {
    local title=$1 pid status=0 i=0 display width stage=preparation started=$SECONDS; shift
    case "$1" in
        fetch_source) stage=checking;;
        prepare_image|prepare_subscription_image) stage=download;;
        backup_panel_data) stage=backup;;
        wait_ready) stage=readiness;;
        verify_database) stage=verifying;;
        compose) stage=applying;;
    esac
    [[ -n $LOG ]] || die 'Не настроен журнал операции'
    operation_log_event STEP "started: $title"
    report_update_progress "$stage" "$title" running
    "$@" >> "$LOG" 2>&1 & pid=$!
    local LC_ALL=C.UTF-8
    if [[ -t 1 && -n $ACCENT ]]; then
        local -a frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')
        while kill -0 "$pid" 2>/dev/null; do
            width=$(terminal_width); display=$title
            ((${#display} <= width-5)) || display="${display:0:width-6}…"
            printf '\r  %s%s%s %s' "$ACCENT" "${frames[i%10]}" "$RESET" "$display"
            i=$((i+1)); sleep .12
        done
        printf '\r\033[2K'
    else
        terminal_text "… $title" '  ' '    '
    fi
    wait "$pid" || status=$?
    operation_log_event STEP "finished: $title; exit=$status elapsed=$((SECONDS-started))s"
    if ((status)); then report_update_progress "$stage" "$title" failed
    else report_update_progress "$stage" "$title" done; fi
    if ((status)); then printf '%s  × %s · журнал: %s%s\n' "$ROSE" "$title" "$LOG" "$RESET" >&2; return "$status"; fi
    info "✓ $title"
}
package_step() {
    if [[ -n $OPERATION_STDERR ]] && [[ -t $OPERATION_STDERR ]]; then
        package_step_command "$@" 2>&"$OPERATION_STDERR"
    else package_step_command "$@"; fi
}
package_step_command() {
    local title=$1 operation=$2 status=0 plan='' stage=checking; shift 2
    [[ -z ${SOURCE:-} ]] || stage=preparation
    local -a apt_command=(apt-get -y -o DPkg::Lock::Timeout=120 -o APT::Get::Assume-No=false "$operation" "$@")
    command -v apt-get >/dev/null || die 'Нужен APT: системные пакеты обновляются на сервере Ubuntu/Debian'
    info "$title"
    [[ -z ${LOG:-} ]] || printf 'APT %s: started\n' "$operation" >> "$LOG"
    report_update_progress "$stage" "$title" running
    if [[ ! -t 0 || ! -t 1 || ! -t 2 ]]; then
        if [[ $operation != update ]]; then
            plan=$(mktemp "${WORK:-${TMPDIR:-/tmp}}/remnacust-apt-plan.XXXXXXXX") || return $?
            LC_ALL=C DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" --simulate > "$plan" 2>&1 || status=$?
            if ((status)); then
                cat -- "$plan" >&2; rm -f -- "$plan"
                report_update_progress "$stage" "$title" failed
                return "$status"
            fi
            if grep -Eq '^(Inst|Conf|Remv) ' "$plan" || ! grep -Eq '^0 upgraded, 0 newly installed, 0 to remove' "$plan"; then
                cat -- "$plan" >&2; rm -f -- "$plan"
                printf 'Системные пакеты требуют обновления в SSH-терминале для возможных вопросов настройки dpkg/debconf. Продолжение APT подтверждается автоматически (-y); --yes не выбирает настройки пакетов.\n' >&2
                report_update_progress "$stage" 'Обновите системные пакеты в SSH-терминале' failed
                return 75
            fi
            rm -f -- "$plan"
        fi
    fi
    if $OPERATION_LOG_ACTIVE && [[ -t 0 && -t 1 && -t 2 ]]; then
        command -v script >/dev/null || die 'Нужен util-linux (script) для интерактивного журнала APT'
        local package_command
        printf -v package_command '%q ' env DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}"
        script --quiet --return --flush --append --echo never --log-out "$LOG" --command "$package_command" || status=$?
    elif $OPERATION_LOG_ACTIVE; then
        DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" 2>&1 | tee -a -- "$LOG" || status=$?
    else
        DEBIAN_FRONTEND=readline NEEDRESTART_MODE=l "${apt_command[@]}" || status=$?
    fi
    [[ -z ${LOG:-} ]] || printf 'APT %s: exit %s\n' "$operation" "$status" >> "$LOG"
    if ((status)); then
        report_update_progress "$stage" "$title" failed
        printf 'Обновление системных пакетов не завершено (код %s). Действие остановлено; исправьте ошибку APT/dpkg и повторите команду.\n' "$status" >&2
        return "$status"
    fi
    report_update_progress "$stage" "$title" done
    info "✓ $title"
}
update_system_packages() {
    [[ $ACTION != --check-release ]] || return 0
    if $DRY_RUN; then
        info 'Пробный запуск: системные пакеты не изменяются'
        return 0
    fi
    case "$ACTION" in install-*|upgrade-*|migrate-remnawave-*) supported_os_codename >/dev/null || return $?;; esac
    if [[ $ACTION == upgrade-panel && ${REMNACUST_UPDATE_JOB:-} =~ ^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$ &&
          ${REMNACUST_RELEASE_ENTRY_FILE:-} == "$ROOT/control/release-${REMNACUST_UPDATE_JOB}.sh" &&
          ( ! -t 0 || ! -t 1 || ! -t 2 ) ]]; then
        info 'Обновление панели без APT. Обслуживание ОС отложено: выполните обновление системных пакетов отдельно в SSH-терминале.'
        report_update_progress checking 'Обслуживание ОС отложено до SSH; обновляется только панель' done
        return 0
    fi
    if [[ -f $ROOT/registry/node.json || -f $ROOT/registry/panel.json ||
          -f $ROOT/registry/subscription-page.json || -n ${CONTAINER:-} ||
          ( $ROOT == /opt/remnacust && -S /var/run/docker.sock ) ]]; then
        info 'Обновление ОС и Docker пропущено. Выполняйте его отдельно в окно обслуживания.'
        return 0
    fi
    package_step 'Обновление списка системных пакетов' update -o APT::Update::Error-Mode=any || return $?
    package_step 'Обновление системных пакетов' upgrade --with-new-pkgs || return $?
    if [[ -f /var/run/reboot-required ]]; then
        info 'Системе нужна перезагрузка. Выполните её отдельно в удобное время; установщик сервер не перезагружает.'
    fi
}
helper() {
    if $OPERATION_LOG_ACTIVE; then python3 "$HELPER" "$@"
    elif [[ -n ${LOG:-} ]]; then python3 "$HELPER" "$@" 2> >(tee -a -- "$LOG" >&2)
    else python3 "$HELPER" "$@"; fi
}
get() { helper get --state "$STATE" --key "$1"; }
compose() {
    local -a args=(); local file
    for file in "${FILES[@]}"; do args+=(-f "$file"); done
    docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" "${args[@]}" "$@"
}
load_state() {
    [[ -f $STATE ]] || die 'Установка не зарегистрирована; используйте migrate-remnawave-panel/node'
    DEPLOY=$(get directory); PROJECT=$(get project)
    mapfile -t FILES < <(get composeFiles); mapfile -t APPS < <(get applications); mapfile -t EXTRAS < <(get extraServices)
    ((${#FILES[@]}&&${#APPS[@]})) || die 'Неполные метаданные установки'
}
capture_running_apps() {
    local service id
    RUNNING_APPS=()
    for service in "${APPS[@]}"; do
        id=$(compose ps --all --quiet "$service")
        if [[ -n $id && $(docker inspect --format '{{.State.Running}}' "$id") == true ]]; then
            RUNNING_APPS+=("$service")
        fi
    done
}
start_selected_apps() {
    local service
    local -a stopped=()
    for service in "${APPS[@]}"; do
        [[ " ${START_APPS[*]} " == *" $service "* ]] || stopped+=("$service")
    done
    if ((${#stopped[@]})); then
        compose up --no-start --no-deps --no-build --pull never "${stopped[@]}" || return $?
    fi
    if ((${#START_APPS[@]})); then
        compose up -d --no-deps --no-build --pull never "${START_APPS[@]}" || return $?
    fi
}
load_restore_apps() {
    # An explicitly empty list means all applications were stopped in the backup.
    python3 - "$STATE" > "$WORK/restore-applications" <<'PY'
import json,sys
s=json.load(open(sys.argv[1]));apps=s.get('runningApplications',s['applications'])
if not isinstance(apps,list) or any(a not in s['applications'] for a in apps):raise SystemExit('Invalid application state')
if apps:print('\n'.join(apps))
PY
    local status=$?
    ((status==0)) || return "$status"
    mapfile -t START_APPS < "$WORK/restore-applications"
}
supported_os_codename() {
    local release=${1:-/etc/os-release} id version
    [[ -f $release ]] || die 'Не определена ОС: отсутствует /etc/os-release'
    # shellcheck disable=SC1090,SC1091
    id=$(unset ID; . "$release"; printf '%s' "${ID:-}")
    # shellcheck disable=SC1090,SC1091
    version=$(unset VERSION_ID; . "$release"; printf '%s' "${VERSION_ID:-}")
    case "$id:$version" in
        ubuntu:22.04) printf jammy;;
        ubuntu:24.04) printf noble;;
        ubuntu:26.04) printf resolute;;
        debian:12) printf bookworm;;
        debian:13) printf trixie;;
        *) die "Поддерживаются Ubuntu 22.04 LTS, Ubuntu 24.04 LTS, Ubuntu 26.04 LTS, Debian 12 и Debian 13. Обнаружено: ${id:-неизвестно} ${version:-неизвестно}";;
    esac
}
prepare_host() {
    local id codename
    codename=$(supported_os_codename) || return $?
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Для установки нужен root на Linux'
    case "$(uname -m)" in x86_64|aarch64) ;; *) die 'Нужна архитектура amd64 или arm64';; esac
    id=$(unset ID; . /etc/os-release; printf '%s' "${ID:-}")
    case "$id" in ubuntu|debian) ;; *) die 'Не определён репозиторий Docker для ОС';; esac
    if ! command -v python3 >/dev/null || ! command -v curl >/dev/null || ! command -v flock >/dev/null || ! command -v tar >/dev/null || ! command -v openssl >/dev/null; then
        package_step 'Подготовка системных пакетов' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Python, curl, util-linux, OpenSSL' install ca-certificates curl python3 util-linux tar openssl || return $?
    fi
    installed_helper || return $?
    if ! command -v docker >/dev/null; then
        package_step 'Индекс пакетов' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Ключи репозитория Docker' install ca-certificates curl || return $?
        install -d -m 0755 /etc/apt/keyrings
        download "https://download.docker.com/linux/$id/gpg" "$WORK/docker.asc"
        install -m 0644 "$WORK/docker.asc" /etc/apt/keyrings/remnacust-docker.asc
        printf 'deb [arch=%s signed-by=/etc/apt/keyrings/remnacust-docker.asc] https://download.docker.com/linux/%s %s stable\n' "$(dpkg --print-architecture)" "$id" "$codename" > /etc/apt/sources.list.d/remnacust-docker.list
        package_step 'Индекс Docker' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Docker Engine и Compose' install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return $?
        systemctl enable --now docker
    fi
    docker info >/dev/null 2>&1 || die 'Docker установлен, но daemon недоступен; текущая установка не изменена'
    if ! docker compose version >/dev/null 2>&1; then
        package_step 'Индекс Compose' update -o APT::Update::Error-Mode=any || return $?
        if apt-cache show docker-compose-plugin >/dev/null 2>&1; then package_step 'Docker Compose plugin' install docker-compose-plugin || return $?
        elif apt-cache show docker-compose-v2 >/dev/null 2>&1; then package_step 'Docker Compose v2' install docker-compose-v2 || return $?
        else die 'Нет пакета Compose v2 в настроенных репозиториях; Docker daemon не изменён'; fi
    fi
    docker compose version >/dev/null || die 'Нужен Docker Compose v2'
}
port_free() {
    python3 - "$1" <<'PY'
import socket,sys
port=int(sys.argv[1])
for family,address in [(socket.AF_INET,'0.0.0.0'),(socket.AF_INET6,'::')]:
    s=socket.socket(family,socket.SOCK_STREAM)
    try:
        if family==socket.AF_INET6:s.setsockopt(socket.IPPROTO_IPV6,socket.IPV6_V6ONLY,1)
        s.bind((address,port))
    except OSError as e:
        if e.errno not in (97,99):raise SystemExit('Порт занят: '+str(port))
    finally:s.close()
PY
}
choose_subscription_port() {
    local candidate=$1 reserved=${2:-}
    while true; do
        if [[ $candidate == 80 || $candidate == 443 || -n $reserved && $candidate == "$reserved" ]]; then
            printf '  Порт сайта подписки должен отличаться от портов панели и HTTPS.\n' >&2
        elif helper validate --port "$candidate" >/dev/null && port_free "$candidate"; then
            printf '%s' "$candidate"; return 0
        fi
        [[ -t 0 ]] && ! $YES || return 1
        printf '  Выберите другой свободный порт; работающие сервисы сохраняются.\n' >&2
        candidate=$(ask_required 'Свободный порт страницы подписки') || return $?
    done
}
panel_processes_ready() {
    local id=$1 service=$2
    [[ $COMPONENT == panel && " ${APPS[*]} " == *" $service "* ]] || return 0
    [[ $service != remnawave-subscription-page ]] || return 0
    docker exec "$id" node -e 'const fs=require("node:fs");if(!fs.existsSync("/opt/pm2/package.json"))process.exit(0);try{const {execFileSync}=require("node:child_process");const rows=JSON.parse(execFileSync("pm2",["jlist"],{timeout:5000,maxBuffer:16*1024*1024,encoding:"utf8"}));const names=new Set(["remnawave-api","remnawave-jobs","remnawave-scheduler"]);const apps=rows.filter(x=>names.has(x.name));process.exit(apps.length&&apps.every(x=>x.pm2_env.status==="online"&&x.pm2_env.restart_time===0)?0:1);}catch{process.exit(1)}' >/dev/null 2>&1
}
node_application_ready() {
    local id=$1 service=$2
    [[ $COMPONENT == node && $service == "$(get mainService)" ]] || return 0
    docker exec "$id" sh -c 'export PATH="/command:$PATH"; exec /command/with-contenv "$@"' sh node -e '
const fs=require("node:fs"),{execFileSync}=require("node:child_process");
function coreReady(){
 const selected="/var/lib/remnawave/core-manager/state.json";
 const selection=fs.existsSync(selected)?JSON.parse(fs.readFileSync(selected,"utf8")):{};
 if(selection.operation?.status==="running")throw Error();
 if(selection.paused===true)return;
 if(process.argv[1]!=="true"&&!fs.existsSync("/var/lib/remnacust/run/core-state/checkpoint.pb"))return;
 const service=process.env.XRAY_S6_SERVICE_DIR||"/run/service/xray";
 const status=()=>execFileSync("/command/s6-svstat",["-o","up,pid",service],{timeout:2000,maxBuffer:4096,encoding:"utf8"}).trim();
 const before=status();if(!/^true [1-9][0-9]*$/.test(before))throw Error();
 const socket=process.env.XTLS_API_SOCKET_PATH;if(!socket)throw Error();let server;
 if(process.env.REMNACUST_NODE_RUNTIME==="1"){
  if(!/^\/run\/remnacust-xray-[a-zA-Z0-9]{10}\/api\.sock$/.test(socket))throw Error();
  const parent=fs.lstatSync(require("node:path").dirname(socket)),info=fs.lstatSync(socket),uid=process.getuid();
  if(!parent.isDirectory()||!info.isSocket()||((parent.mode|info.mode)&0o077)||parent.uid!==uid||info.uid!==uid)throw Error();
  server="unix:"+socket;
 }else if(/^xtls-api-[a-zA-Z0-9]{10}$/.test(socket)){
  server="unix-abstract:"+socket;
 }else if(socket.startsWith("/")){
  server="unix:"+socket;
 }else{throw Error();
 }
 const binary=fs.existsSync("/usr/local/bin/rw-core")?"/usr/local/bin/rw-core":"/usr/local/bin/xray";
 const response=JSON.parse(execFileSync(binary,["api","statssys","--server="+server,"--timeout=2"],{timeout:3000,maxBuffer:8192,encoding:"utf8"}));
 if(!response||typeof response!=="object"||Array.isArray(response)||status()!==before)throw Error();
}
const s=require("node:net").connect(Number(process.env.NODE_PORT||2222),"127.0.0.1");
s.on("connect",()=>{s.destroy();try{coreReady();process.exit(0);}catch{process.exit(1);}});
s.on("error",()=>process.exit(1));setTimeout(()=>process.exit(1),10000);
' "$NODE_CORE_REQUIRED" >/dev/null 2>&1
}
wait_ready() {
    local service id state before attempt ready
    for service in "${START_APPS[@]}"; do
        id=$(compose ps --all --quiet "$service")
        [[ -n $id ]] || return 1
        ready=false
        for ((attempt=1; attempt<=90; attempt++)); do
            state=$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$id")
            if [[ $state == healthy ]] && panel_processes_ready "$id" "$service" && node_application_ready "$id" "$service"; then ready=true; break; fi
            if [[ $state == unhealthy || $state == exited || $state == dead ]]; then return 1; fi
            if (( $(docker inspect --format '{{.RestartCount}}' "$id") >= 3 )); then return 1; fi
            if [[ $state == running ]]; then
                before=$(docker inspect --format '{{.State.Running}} {{.RestartCount}} {{.State.StartedAt}}' "$id")
                sleep 5
                if [[ $(docker inspect --format '{{.State.Running}} {{.RestartCount}} {{.State.StartedAt}}' "$id") == "$before" ]]; then
                    if node_application_ready "$id" "$service" && panel_processes_ready "$id" "$service"; then ready=true; break; fi
                fi
            fi
            sleep 2
        done
        $ready || return 1
    done
}
prepare_image() {
    [[ -f $SOURCE/images.json ]] || die 'В этом старом выпуске нет готовых Docker-образов. Выберите latest; сборка на сервере отключена.'
    if docker image inspect "$IMAGE" > "$WORK/image.inspect.json" 2>/dev/null; then
        verify_loaded_image
        return
    fi
    local docker_directory free_kb needed_kb
    docker_directory=$(docker info --format '{{.DockerRootDir}}')
    free_kb=$(df -Pk "$docker_directory" | awk 'NR==2 {print $4}')
    needed_kb=$(( $(image_field size) * 4 / 1024 + 512 * 1024 ))
    ((free_kb >= needed_kb)) || die 'Недостаточно места для скачивания и распаковки Docker-образа; текущая установка не изменена'
    if docker pull "$(image_field registry)"; then
        docker tag "$(image_field registry)" "$IMAGE"
        docker image inspect "$IMAGE" > "$WORK/image.inspect.json"
        verify_loaded_image
        return
    fi
    info 'GHCR недоступен; скачиваем тот же проверенный образ из GitHub Release'
    download "$(image_field url)" "$WORK/image.tar.gz"
    python3 "$HELPER_ROOT/images.py" archive --image "${IMAGE_METADATA:-$WORK/image.json}" --file "$WORK/image.tar.gz"
    docker load --input "$WORK/image.tar.gz"
    docker image inspect "$IMAGE" > "$WORK/image.inspect.json"
    verify_loaded_image
}
verify_loaded_image() {
    if python3 "$HELPER_ROOT/images.py" inspect --image "${IMAGE_METADATA:-$WORK/image.json}" --file "$WORK/image.inspect.json" --quiet; then return; fi
    # Import into containerd may regenerate the manifest. Verify its exact config,
    # including layer digests, without writing another image copy to the server.
    docker save "$IMAGE" | python3 "$HELPER_ROOT/images.py" saved --image "${IMAGE_METADATA:-$WORK/image.json}"
}
image_field() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]])' "${IMAGE_METADATA:-$WORK/image.json}" "$1"; }
select_subscription_image() {
    python3 "$HELPER_ROOT/images.py" select --root "$SOURCE" --tag "$TAG" --assets "$WORK/release.json" \
        --repository "$REPO" --component subscription-page --architecture "$(dpkg --print-architecture)" > "$WORK/subscription-image.json"
    local IMAGE_METADATA="$WORK/subscription-image.json"
    SUBSCRIPTION_IMAGE=$(image_field image)
    SUBSCRIPTION_IMAGE_VERSION=$(image_field version)
}
prepare_subscription_image() {
    local IMAGE=$SUBSCRIPTION_IMAGE IMAGE_METADATA="$WORK/subscription-image.json"
    prepare_image
}
find_existing() {
    local main id
    main=remnawave; [[ $COMPONENT != node ]] || main=remnanode
    if [[ -n $CONTAINER ]]; then id=$CONTAINER
    elif [[ -n $DIRECTORY || -n $COMPOSE_FILE ]]; then
        DEPLOY=${DIRECTORY:-$(dirname "$COMPOSE_FILE")}; DEPLOY=$(realpath "$DEPLOY")
        if [[ -n $COMPOSE_FILE ]]; then FILES=("$(realpath "$COMPOSE_FILE")")
        else for id in compose.json compose.yml compose.yaml docker-compose.yml docker-compose.yaml; do [[ ! -f $DEPLOY/$id ]] || { FILES=("$DEPLOY/$id"); break; }; done; fi
        ((${#FILES[@]})) || die 'В каталоге нет Compose-файла'
        local -a args=(); for id in "${FILES[@]}"; do args+=(-f "$id"); done
        id=$(docker compose --project-directory "$DEPLOY" "${args[@]}" ps --all --quiet "$main")
        [[ -n $id ]] || die 'Не найден контейнер приложения; укажите --container'
    else
        local -a ids=(); mapfile -t ids < <(docker ps --all --filter "label=com.docker.compose.service=$main" --format '{{.ID}}')
        ((${#ids[@]}==1)) || die 'Укажите --directory или --container: контейнер не найден либо их несколько'
        id=${ids[0]}
    fi
    docker inspect "$id" > "$WORK/container.before.json"
    local -a discovery=(); [[ -z $DIRECTORY ]] || discovery=(--directory "$DIRECTORY")
    [[ -z $COMPOSE_FILE ]] || discovery+=(--compose-file "$(realpath "$COMPOSE_FILE")")
    helper discover --inspect "$WORK/container.before.json" --component "$COMPONENT" --target "$WORK/state.json" "${discovery[@]}"
    if [[ -f $ROOT/registry/$COMPONENT.json ]]; then
        python3 - "$WORK/state.json" "$ROOT/registry/$COMPONENT.json" <<'PY'
import json,sys
p=sys.argv[1];new=json.load(open(p));old=json.load(open(sys.argv[2]))
if new['project']==old['project'] and new['directory']==old['directory']:
 for key in ['nodeDomain','nodeSiteMode','nodeSitePort','nodeInboundPort','nodeSelfstealPort','nodeHttpRedirect','panelDomain','proxy','apiPort','extraServices','version','image','ownedServices','tls','subscriptionUrls','subscriptionPage','subscriptionPort','subscriptionTokenUuid','subscriptionMigration','composeEntryPoint']:
  if key in old and (key != 'apiPort' or key not in new) and (key != 'composeEntryPoint' or old[key] in new.get('composeFiles',[])):new[key]=old[key]
 json.dump(new,open(p,'w'),indent=2)
PY
    fi
    STATE="$WORK/state.json"; load_state
    cp "$STATE" "$WORK/state.before.json"
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.before.json"
    local -a project_ids=(); mapfile -t project_ids < <(docker ps --all --quiet --filter "label=com.docker.compose.project=$PROJECT")
    docker inspect "${project_ids[@]}" > "$WORK/project-containers.json"
    local -a subscription_options=()
    if [[ $COMPONENT == panel && $IMAGE != discovery-only ]]; then subscription_migration_wizard; fi
    if [[ $COMPONENT == panel && $IMAGE != discovery-only ]] && python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(not (s.get("subscriptionPage") or s.get("subscriptionMigration")))' "$STATE"; then
        select_subscription_image
        step 'Готовый образ сайта подписки' prepare_subscription_image
        subscription_options=(--subscription-image "$SUBSCRIPTION_IMAGE")
    fi
    helper transform --source "$WORK/compose.before.json" --inspect "$WORK/container.before.json" --roles "$WORK/project-containers.json" --component "$COMPONENT" --image "$IMAGE" "${subscription_options[@]}" --target "$WORK/compose.after.json" --state "$STATE"
    panel_ipv6_candidate "$WORK/compose.after.json"
    mapfile -t APPS < <(get applications)
    capture_running_apps
    START_APPS=("${RUNNING_APPS[@]}")
    NODE_CORE_REQUIRED=false
    if [[ $COMPONENT == node && " ${START_APPS[*]} " == *" $(get mainService) "* ]] &&
        docker exec "$id" node -e 'try{const s=require("node:child_process").execFileSync("/command/s6-svstat",["-o","up,pid",process.env.XRAY_S6_SERVICE_DIR||"/run/service/xray"],{timeout:2000,maxBuffer:4096,encoding:"utf8"}).trim();process.exit(/^true [1-9][0-9]*$/.test(s)?0:1);}catch{process.exit(1)}' >/dev/null 2>&1; then
        NODE_CORE_REQUIRED=true
    fi
    python3 - "$WORK/state.before.json" "${APPS[@]}" <<'PY'
import json,sys
p=sys.argv[1];s=json.load(open(p));s['applications']=sys.argv[2:];json.dump(s,open(p,'w'),indent=2)
PY
}
subscription_migration_wizard() {
    local script="$HELPER_ROOT/subscription_migration.py" count choice index
    [[ -f $script ]] || return 0
    if python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(not (s.get("subscriptionMigration") or s.get("subscriptionPage")))' "$STATE"; then return 0; fi
    [[ $ACTION == migrate-remnawave-panel || $ACTION == upgrade-panel ]] || return 0
    local -a candidates=()
    mapfile -t candidates < <(docker ps --all --quiet)
    (("${#candidates[@]}")) || return 0
    docker inspect "${candidates[@]}" > "$WORK/subscription-containers.json"
    python3 -I "$script" discover --panel "$WORK/container.before.json" --containers "$WORK/subscription-containers.json" --output "$WORK/subscription-candidates.json"
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))))' "$WORK/subscription-candidates.json")
    ((count > 0)) || return 0
    python3 - "$WORK/subscription-candidates.json" <<'PY'
import json,sys
for index,item in enumerate(json.load(open(sys.argv[1])),1):
 print(f"  {index}. Сайт подписки: {item['project']}/{item['service']} · {item['directory']}")
PY
    if $SUBSCRIPTION_PAGE_SET; then
        choice=no; if $SUBSCRIPTION_PAGE; then choice=yes; fi
    elif [[ -t 0 ]]; then
        choice=$(ask_yes_no 'Перенести установленную страницу подписки на Remnacust?') || return $?
    else choice=no; fi
    if [[ $choice != yes ]]; then info 'Страница подписки сохранена без изменений.'; return 0; fi
    index=1
    if ((count > 1)); then
        while true; do
            index=$(ask_required 'Номер страницы для переноса') || return $?
            if [[ $index =~ ^[0-9]{1,3}$ ]] && ((10#$index>=1 && 10#$index<=count)); then index=$((10#$index)); break; fi
            printf '  Выберите номер от 1 до %s.\n' "$count" >&2
        done
    fi
    python3 -I "$script" select --source "$WORK/subscription-candidates.json" --index "$((index-1))" --state "$STATE"
    if [[ -z $PAGE_PANEL_URL && -t 0 ]] && ! $YES; then
        choice=$(ask_yes_no 'Использовать эту панель для переносимой страницы подписки?' y) || return $?
        if [[ $choice != yes ]]; then PAGE_PANEL_URL=$(ask_required 'HTTPS адрес другой панели') || return $?; fi
    fi
}
subscription_migration_apply() {
    local script="$HELPER_ROOT/subscription_migration.py" token_uuid id
    [[ -n $SUBSCRIPTION_IMAGE && -f $script ]] || return 1
    token_uuid=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["subscriptionMigration"]["tokenUuid"])' "$STATE")
    id=$(compose ps --quiet "$(get mainService)")
    local -a connection_options=()
    if [[ -n $PAGE_PANEL_URL && $PAGE_PANEL_URL != auto ]]; then
        subscription_page_token "$PAGE_PANEL_URL" "$WORK/migration-subscription-token.txt" || return $?
        connection_options=(--panel-url "$PAGE_PANEL_URL")
    else
        docker exec -i --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" "$id" node - < "$HELPER_ROOT/subscription.cjs" > "$WORK/migration-subscription-token.txt"
    fi
    chmod 600 "$WORK/migration-subscription-token.txt"
    local result=0
    python3 -I "$script" upgrade --state "$STATE" --image "$SUBSCRIPTION_IMAGE" --token "$WORK/migration-subscription-token.txt" --backup-root "$ROOT/backups" --version "${COMPONENT_VERSION:-${TAG#v}}" --release "$TAG" "${connection_options[@]}" || result=$?
    rm -f -- "$WORK/migration-subscription-token.txt"
    if ((result != 0)); then info 'Панель обновлена. Перенос сайта не завершён; предыдущая конфигурация сайта восстановлена.'; return "$result"; fi
}

backup_panel_data() {
    local id
    id=$(compose ps --all --quiet "$(get mainService)")
    [[ -n $id ]] || return 1
    local backup_image=${IMAGE:-$(docker inspect --format '{{.Config.Image}}' "$id")}
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$backup_image" - > "$BACKUP/database.dump" <<'JS'
const {spawnSync}=require('node:child_process');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const result=spawnSync('pg_dump',['--format=custom'],{env,stdio:'inherit'});process.exit(result.status??1);
JS
    [[ -s $BACKUP/database.dump ]] || return 1
    docker run --rm -i --entrypoint pg_restore "$backup_image" --list < "$BACKUP/database.dump" > "$BACKUP/database.toc"
    grep -q 'TABLE DATA public users ' "$BACKUP/database.toc"
}
backup_current() {
    capture_running_apps
    BACKUP="$ROOT/backups/$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    mkdir -p "$BACKUP"; chmod 700 "$BACKUP"
    if [[ -f $WORK/state.before.json ]]; then cp "$WORK/state.before.json" "$BACKUP/state.before.json"; else cp "$STATE" "$BACKUP/state.before.json"; fi
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$BACKUP/compose.before.json"
    local i=0 file; for file in "${FILES[@]}"; do cp -p "$file" "$BACKUP/original-$i"; i=$((i+1)); done
    [[ ! -f $DEPLOY/.env ]] || cp -L -p "$DEPLOY/.env" "$BACKUP/environment.before"
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$BACKUP/container.before.json"
    python3 - "$BACKUP" "${RUNNING_APPS[@]}" <<'PY'
import json,pathlib,shutil,sys
p=pathlib.Path(sys.argv[1]);s=json.load(open(p/'state.before.json'));c=json.load(open(p/'container.before.json'))[0]
s['image']=c['Config']['Image'];s['runningApplications']=sys.argv[2:];(p/'state.before.json').write_text(json.dumps(s,indent=2))
config=json.load(open(p/'compose.before.json'));files={}
for service in config['services'].values():
 for item in service.get('env_file',[]):
  f=pathlib.Path(item.get('path') if isinstance(item,dict) else item)
  if f.is_file():files[str(f.resolve())]=None
for i,path in enumerate(files):
 name='env-file-'+str(i);shutil.copyfile(path,p/name);files[path]=name
(p/'env-files.json').write_text(json.dumps(files,indent=2))
PY
    if [[ $COMPONENT == panel ]]; then step 'Согласованная копия PostgreSQL' backup_panel_data; fi
    find "$BACKUP" -maxdepth 1 -type f -exec chmod 600 {} +
    backup_hashes
    info "Резервная копия: $BACKUP"
}
recover() {
    local result=${1:-$?}; trap - ERR; trap '' INT TERM HUP; set +e
    operation_log_event ERROR "exit=$result line=${BASH_LINENO[0]} functions=${FUNCNAME[*]} rollback=$CHANGED database-changed=$DB_CHANGED"
    if $CHANGED && [[ -n $BACKUP ]]; then
        if [[ $COMPONENT == node ]] || ! $DB_CHANGED; then
            if [[ $COMPONENT == node ]] && ! compose stop "${APPS[@]}" >> "$LOG" 2>&1; then
                info 'Не удалось остановить новую ноду; автоматический откат не запускает второй экземпляр'
                exit "${result:-1}"
            fi
            helper restore-compose --directory "$BACKUP" >> "$LOG" 2>&1 || { info 'Не удалось восстановить Compose; приложения не запускаются'; exit "${result:-1}"; }
            STATE="$BACKUP/state.before.json"; load_state
            load_restore_apps >> "$LOG" 2>&1 || { info 'Не удалось прочитать исходное состояние запуска; приложения не запускаются'; exit "${result:-1}"; }
            local pending=false
            if [[ $COMPONENT == node && -f $WORK/node-state-plan.json ]]; then
                pending=$(python3 - "$WORK/node-state-plan.json" "$BACKUP/compose-files.before.json" <<'PY'
import json,sys
plan,manifest=[json.load(open(path)) for path in sys.argv[1:]]
print('true' if plan['copies'] and not manifest.get('nodeStateRollback') else 'false')
PY
                ) || { info 'Состояние snapshot не подтверждено; пересоздание исходной ноды запрещено'; exit "${result:-1}"; }
            fi
            if $pending; then
                local original primary
                original=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[0]["Id"])' "$BACKUP/container.before.json")
                primary=$(get mainService)
                if [[ ! $original =~ ^[a-f0-9]{12,64}$ ]] || [[ $(docker inspect --format '{{.Id}}' "$original" 2>/dev/null) != "$original" ]]; then
                    info 'Исходный контейнер с PRIVATE state недоступен; пересоздание до завершённого snapshot запрещено'
                    exit "${result:-1}"
                fi
                if [[ " ${START_APPS[*]} " == *" $primary "* ]] && ! docker start "$original" >> "$LOG" 2>&1; then
                    info 'Исходную ноду не удалось запустить; её PRIVATE state сохранён в прежнем контейнере'
                    exit "${result:-1}"
                fi
            else
                if [[ $COMPONENT == node ]] && ! verify_node_image_policy >> "$LOG" 2>&1; then
                    info 'Предыдущий образ не поддерживает сохранённые квоты или состояние портов; нода оставлена остановленной. Установите совместимый выпуск, не обнуляя состояние.'
                    exit "${result:-1}"
                fi
                if ! start_selected_apps >> "$LOG" 2>&1; then
                    info 'Предыдущую версию не удалось запустить; сохранённое состояние не обнулялось'
                    exit "${result:-1}"
                fi
            fi
            if ! wait_ready >> "$LOG" 2>&1; then
                info 'Готовность предыдущей версии не подтверждена; проверьте status и журнал'
                exit "${result:-1}"
            fi
            if ! helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json" >> "$LOG" 2>&1; then
                info 'Предыдущая версия запущена, но реестр управления не обновился; сохраните журнал и проверьте status'
                exit "${result:-1}"
            fi
            info 'Возвращена предыдущая конфигурация приложения; проверьте status'
        else
            compose stop "${APPS[@]}" >> "$LOG" 2>&1
            printf '%s  Процессы панели остановлены. Копия: %s\n  Восстановление: remnacust restore-panel --backup %q%s\n' "$ROSE" "$BACKUP" "$BACKUP" "$RESET" >&2
        fi
    fi
    printf '%s  Операция не завершена; журнал: %s%s\n' "$ROSE" "$LOG" "$RESET" >&2
    exit "${result:-1}"
}
verify_node_image_policy() {
    # The probe has no public ports and starts no daemon. An old image must not
    # silently ignore reserves already issued to this persistent node state.
    compose run --rm --no-deps --pull never -T --entrypoint node "$(get mainService)" -e '
const fs=require("node:fs");let policy={};
try{policy=JSON.parse(fs.readFileSync("/var/lib/remnanode/host-policy.json","utf8"));}
catch(error){if(error.code!=="ENOENT")process.exit(2);}
const required=[];
const userQuota="remnacust-user-quota-reserves-v1";let userRequired=false;
function privateState(file,limit){
 let info;try{info=fs.lstatSync(file);}catch(error){if(error.code==="ENOENT")return null;throw error;}
 if(!info.isFile()||info.isSymbolicLink()||info.size>limit)throw Error("Invalid private quota state");
 const parent=fs.lstatSync(require("node:path").dirname(file)),uid=process.getuid?.();if(!parent.isDirectory()||parent.isSymbolicLink()||((info.mode|parent.mode)&0o077)||(uid!==undefined&&(info.uid!==uid||parent.uid!==uid)))throw Error("Quota state must remain private");
 const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
 try{const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>limit)throw Error("Private state changed");const data=Buffer.alloc(limit+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}if(count>limit)throw Error("Private state too large");return data.subarray(0,count);}finally{fs.closeSync(fd);}
}
try{
 const portPlan=privateState("/var/lib/remnanode/core/port-plan-state.json",1024);
 if(portPlan){
  const state=JSON.parse(portPlan.toString());
  const counter=value=>typeof value==="string"&&/^[1-9][0-9]{0,18}$/.test(value)&&BigInt(value)<=9223372036854775807n;
  if(!state||![1,2].includes(state.version)||!counter(state.revision)||typeof state.enabled!=="boolean"||typeof state.required!=="boolean"||
   (state.appliedRevision!==null&&(!counter(state.appliedRevision)||BigInt(state.appliedRevision)>BigInt(state.revision)))||
   (state.enabled&&!state.required)||(state.appliedRevision===state.revision&&state.required!==state.enabled))process.exit(4);
  if(state.version===2){
   const capability="remnacust-port-plan-delivery-v2",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
   if(boot.PORT_PLAN_DELIVERY_CAPABILITY!==capability||typeof boot.validateSavedPortPlan!=="function")process.exit(4);
   boot.validateSavedPortPlan(state);
   const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
   if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
   const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
   try{
    const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>64*1024*1024)process.exit(4);
    const data=Buffer.alloc(opened.size+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}
    if(count!==opened.size||!data.subarray(0,count).includes(Buffer.from(capability)))process.exit(4);
   }finally{fs.closeSync(fd);}
  }else if(state.delivery!==undefined||state.pluginDirty!==undefined||state.appliedInputsHash!==undefined||state.desiredPluginHash!==undefined)process.exit(4);
  if(state.required)required.push("remnacust-live-ports-v1");
 }
 const recoveryRequired=privateState("/var/lib/remnanode/quota/recovery-required.json",8192);
 let recovery;try{recovery=privateState("/var/lib/remnanode/quota/recovery.json",8192);}catch(error){if(!recoveryRequired)throw error;recovery=Buffer.from("{}");}
 if(recovery||recoveryRequired){
  const capability="remnacust-quota-recovery-fence-v1",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_RECOVERY_FENCE!==capability||typeof boot.verifyRecoveryState!=="function")process.exit(4);
  boot.verifyRecoveryState(recoveryRequired,recovery);required.push(capability);
  const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
  if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
  const fd=fs.openSync(file,fs.constants.O_RDONLY|(fs.constants.O_NOFOLLOW||0)|(fs.constants.O_NONBLOCK||0));
  try{
   const opened=fs.fstatSync(fd);if(!opened.isFile()||opened.dev!==info.dev||opened.ino!==info.ino||opened.size>64*1024*1024)process.exit(4);
   const data=Buffer.alloc(opened.size+1);let count=0;while(count<data.length){const n=fs.readSync(fd,data,count,data.length-count,count);if(n===0)break;count+=n;}
   if(count!==opened.size||!data.subarray(0,count).includes(Buffer.from(capability)))process.exit(4);
  }finally{fs.closeSync(fd);}
 }
 const marker=privateState("/var/lib/remnanode/quota/user-quota-required",128);
 const ledger=privateState("/var/lib/remnanode/quota/ledger.json",16*1024*1024);
 let registered=false,watermarked=false;
 if(ledger){
  const frames=ledger.toString().split("\n");if(frames.length>1&&frames.at(-1)!=="")process.exit(2);
  for(let i=0;i<frames.length;i++){
   const frame=frames[i];if(!frame&&i===frames.length-1&&i>0)break;
   const record=JSON.parse(frame),start=frame.indexOf("\"payload\":"),end=frame.lastIndexOf(",\"sha256\":");
   if(start<0||end<start||require("node:crypto").createHash("sha256").update(frame.slice(start+10,end)).digest("hex")!==record.sha256||
    !["remnacust-quota-reserves-v1","remnacust-quota-registrations-v1","remnacust-quota-watermarks-v1"].includes(record.payload?.version)||
    (registered&&record.payload.version==="remnacust-quota-reserves-v1")||
    (watermarked&&record.payload.version!=="remnacust-quota-watermarks-v1"))process.exit(2);
   registered=record.payload.version!=="remnacust-quota-reserves-v1";
   watermarked=record.payload.version==="remnacust-quota-watermarks-v1";
  }
 }
 if(registered||policy.quotaRegistrations){
  const capability="remnacust-quota-registrations-v1";
  if(policy.quotaRegistrations!==capability||policy.offlineReserves!=="remnacust-quota-reserves-v1")process.exit(2);
  const boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_REGISTRATION_CAPABILITY!==capability||typeof boot.registeredQuotaJournal!=="function")process.exit(4);
  const bundlePath="/opt/app/dist/main.js",bundleInfo=fs.lstatSync(bundlePath);
  if(!bundleInfo.isFile()||bundleInfo.isSymbolicLink()||bundleInfo.size>64*1024*1024)process.exit(4);
  const bundle=fs.readFileSync(bundlePath);
  if(bundle.length>64*1024*1024||!bundle.includes(Buffer.from(capability)))process.exit(4);
  required.push(capability);
 }
 if(watermarked||policy.quotaCheckpoint){
  const capability="remnacust-quota-watermarks-v1",boot=require("/etc/s6-overlay/scripts/core-boot.cjs");
  if(boot.QUOTA_WATERMARK_CAPABILITY!==capability||typeof boot.quotaJournalCheckpoint!=="function"||typeof boot.verifyQuotaCheckpoint!=="function")process.exit(4);
  boot.verifyQuotaCheckpoint(policy,boot.quotaJournalCheckpoint(ledger));
  const file="/opt/app/dist/main.js",info=fs.lstatSync(file);
  if(!info.isFile()||info.isSymbolicLink()||info.size>64*1024*1024)process.exit(4);
  const bytes=fs.readFileSync(file);if(bytes.length>64*1024*1024||!bytes.includes(Buffer.from(capability)))process.exit(4);
  required.push(capability);
 }
 if(marker){if(marker.toString()!==userQuota+"\n")process.exit(2);userRequired=true;}
 const cached=privateState("/var/lib/remnacust/run/core-state/checkpoint.pb",16*1024*1024+128);
 if(cached){
  const global="REMNACUST-CORE-STATE-2-USER-QUOTA\n",legacy="REMNACUST-CORE-STATE-1\n";
  const header=cached.subarray(0,global.length).toString()===global?global:legacy;
  const checksum=cached.subarray(header.length,header.length+64).toString(),payload=cached.subarray(header.length+65);
  if(cached.subarray(0,header.length).toString()!==header||!/^[a-f0-9]{64}$/.test(checksum)||cached[header.length+64]!==10||payload.length>16*1024*1024||require("node:crypto").createHash("sha256").update(payload).digest("hex")!==checksum)process.exit(2);
  userRequired ||= header===global;
 }
}catch{process.exit(2);}
if(userRequired||policy.userQuota){if(policy.userQuota!==userQuota)process.exit(2);required.push(userQuota);}
try{fs.lstatSync("/var/lib/remnanode/usage");required.push("remnacust-usage-receipts-v1");}
catch(error){if(error.code!=="ENOENT")process.exit(2);}
if(policy.offlineReserves){
 if(policy.offlineReserves!=="remnacust-quota-reserves-v1")process.exit(3);
 required.push("remnacust-quota-reserves-v1");
}
if(Object.values(policy.groups??{}).some(group=>group?.fenceAll===true||Object.values(group?.fencedOwners??{}).includes(true)))required.push("remnacust-quota-fences-v1");
if(required.some(marker=>marker===userQuota||marker==="remnacust-usage-receipts-v1"||marker==="remnacust-quota-reserves-v1"))required.push("remnacust-unreserved-usage-v1");
function selectedCore(){
 const saved=privateState("/var/lib/remnawave/core-manager/state.json",1024*1024);
 if(!saved)return {path:"/usr/local/bin/xray"};
 let state=JSON.parse(saved.toString());
 if(state.operation?.status==="running"){
  if(!state.recovery)throw Error("Missing core recovery selection");
  state=state.recovery;
 }
 if(!["profile","managed","bundled"].includes(state.mode)||typeof state.paused!=="boolean")throw Error("Invalid core selection");
 const binary=state.binary;
 if(state.mode==="bundled"&&["/usr/local/bin/xray","/usr/local/bin/xray-default"].includes(binary?.path))return {path:binary.path};
 if(!binary){if(state.mode==="managed")throw Error("Missing managed core");return {path:"/usr/local/bin/xray"};}
 if(!/^[a-f0-9]{64}$/.test(binary.sha256)||binary.path!=="/var/lib/remnawave/core-manager/"+binary.sha256)throw Error("Invalid managed core");
 return {path:binary.path,sha256:binary.sha256};
}
if(required.length){
 try{
  const selected=selectedCore(),details=fs.lstatSync(selected.path);if(!details.isFile()||details.isSymbolicLink()||details.size>192*1024*1024)process.exit(3);
  const binary=fs.readFileSync(selected.path);
  if(binary.length>192*1024*1024||(selected.sha256&&require("node:crypto").createHash("sha256").update(binary).digest("hex")!==selected.sha256))process.exit(3);
  if(required.some(marker=>!binary.includes(Buffer.from(marker))))process.exit(3);
 }catch{process.exit(3);}
}
'
}
install_cli() {
    local bin_directory=${1:-/usr/local/bin} cache_directory=${2:-/usr/local/lib/remnacust-installer/helpers} temporary
    prepare_helpers_install "$cache_directory"
    bash -n "$WORK/installer-entry.sh"
    install -d -m 0755 "$bin_directory"
    temporary=$(mktemp "$bin_directory/.remnacust.XXXXXXXX")
    if ! install -m 0755 "$WORK/installer-entry.sh" "$temporary"; then rm -f -- "$temporary"; return 1; fi
    mv -f -- "$temporary" "$bin_directory/remnacust"
    ln -sfn "$bin_directory/remnacust" "$bin_directory/remnacust-installer"
    ln -sfn "$bin_directory/remnacust" "$bin_directory/remnacust-setup"
}
configure_panel_updates() {
    [[ $COMPONENT == panel && -f $HELPER_ROOT/update-agent.py ]] || return 0
    if [[ ! -d /run/systemd/system ]]; then
        info 'Обновление из панели требует systemd; обновление через remnacust доступно'
        return 0
    fi
    prepare_helpers_install
    local target=$1
    local -a options=()
    [[ ! -f $WORK/container.before.json ]] || options+=(--inspect "$WORK/container.before.json")
    python3 -B "$INSTALLED_HELPER_ROOT/update-agent.py" --root "$ROOT" setup --state "$STATE" --compose "$target" "${options[@]}" >> "$LOG" 2>&1
}
management_menu() {
    local choice
    terminal_section 'Выберите компонент'
    terminal_action 1 'Панель' ''
    terminal_action 2 'Нода' ''
    terminal_action 3 'Страница подписки' ''
    terminal_action 0 'Назад' ''
    choice=$(ask_menu_choice 3) || return $?
    case "$choice" in
        1) COMPONENT=panel;; 2) COMPONENT=node;; 3) COMPONENT=subscription-page;; 0) ACTION=''; return 0;;
    esac
    component_menu
}
component_title() {
    case "$COMPONENT" in panel) printf 'Панель';; node) printf 'Нода';; subscription-page) printf 'Страница подписки';; esac
}
component_menu() {
    local choice maximum=7
    terminal_section "Управление · $(component_title)"
    terminal_action 1 'Состояние' status
    terminal_action 2 'Адреса и файлы настроек' show-config
    terminal_action 3 'Журнал приложения' logs
    terminal_action 4 'Запустить' start
    terminal_action 5 'Остановить' stop
    terminal_action 6 'Перезапустить' restart
    terminal_action 7 'Сменить домен и сертификат' change-domain
    if [[ $COMPONENT == panel ]]; then
        terminal_action 8 'Перечитать сертификат' renew-panel-certificate
        maximum=8
    elif [[ $COMPONENT == node ]]; then
        terminal_action 8 'Перечитать сертификат' renew-node-certificate
        terminal_action 9 'Выбрать другой случайный сайт' configure-node-site
        maximum=9
    elif [[ $COMPONENT == subscription-page ]]; then
        terminal_action 8 'Удалить страницу; сохранить настройки и данные' uninstall-subscription-page
        terminal_action 9 'Сменить панель и API-токен' configure-subscription-page
        maximum=9
    fi
    terminal_action 0 'Назад' ''
    choice=$(ask_menu_choice "$maximum") || return $?
    case "$choice" in
        1) ACTION=status;; 2) ACTION=show-config;; 3) ACTION=logs;; 4) ACTION=start;;
        5) ACTION=stop;; 6) ACTION=restart;; 7) ACTION=change-domain;;
        8) if [[ $COMPONENT == subscription-page ]]; then ACTION=uninstall-subscription-page; else ACTION=renew-$COMPONENT-certificate; fi;;
        9) if [[ $COMPONENT == node ]]; then ACTION=configure-node-site; else ACTION=configure-subscription-page; fi;; 0) ACTION='';;
    esac
}
service_menu() {
    local selected_component
    terminal_section 'Компонент для обслуживания'
    terminal_action 1 'Панель' ''; terminal_action 2 'Нода' ''; terminal_action 3 'Страница подписки' ''; terminal_action 0 'Назад' ''
    selected_component=$(ask_menu_choice 3) || return $?
    case "$selected_component" in
        1) COMPONENT=panel;; 2) COMPONENT=node;; 3) COMPONENT=subscription-page; component_menu; return;; 0) ACTION=''; return 0;;
    esac
    local panel_available=false node_available=false current_available=false
    local panel_note='Панель не установлена' node_note='Нода не установлена' current_note='Компонент не найден'
    if component_installed panel; then panel_available=true; panel_note=''; fi
    if component_installed node; then node_available=true; node_note=''; fi
    case "$COMPONENT" in
        panel) current_available=$panel_available; current_note=$panel_note;;
        node) current_available=$node_available; current_note=$node_note;;
    esac
    terminal_section "Обслуживание · $(component_title)"
    terminal_action 1 'Проверить состояние' status "$current_note" "$current_available"
    terminal_action 2 'Журнал приложения' logs "$current_note" "$current_available"
    terminal_action 3 'Запустить' start "$current_note" "$current_available"
    terminal_action 4 'Остановить' stop "$current_note" "$current_available"
    terminal_action 5 'Перезапустить' restart "$current_note" "$current_available"
    terminal_action 6 'Создать копию панели' backup-panel "$panel_note" "$panel_available"
    terminal_action 7 'Восстановить из копии' restore-panel "$panel_note" "$panel_available"
    terminal_action 8 'Сертификат ноды' renew-node-certificate "$node_note" "$node_available"
    terminal_action 9 'Проверить панель' check-panel "$panel_note" "$panel_available"
    terminal_action 10 'Сертификат панели' renew-panel-certificate "$panel_note" "$panel_available"
    terminal_action 0 'Назад' ''
    terminal_rule
    local choice
    choice=$(ask_menu_choice 10) || return $?
    case "$choice" in 1) ACTION=status;;2) ACTION=logs;;3) ACTION=start;;4) ACTION=stop;;5) ACTION=restart;;6) ACTION=backup-panel;;7) ACTION=restore-panel;;8) ACTION=renew-node-certificate; COMPONENT=node;;9) ACTION=check-panel; COMPONENT=panel;;10) ACTION=renew-panel-certificate; COMPONENT=panel;;0) ACTION='';;esac
}
select_managed_page() {
    [[ -z $PAGE_ID ]] || return 0
    local count choice
    python3 -I "$HELPER_ROOT/subscription_pages.py" list --root "$ROOT" > "$WORK/managed-pages.json"
    count=$(python3 - "$WORK/managed-pages.json" <<'PY'
import json,sys
print(len(json.load(open(sys.argv[1]))))
PY
    )
    ((count > 0)) || die 'Зарегистрированных страниц подписки нет'
    python3 - "$WORK/managed-pages.json" <<'PY'
import json,sys
states={'running':'работает','healthy':'работает, исправна','exited':'остановлена','created':'создана, не запущена','missing':'контейнер отсутствует, сохранены только настройки','unavailable':'состояние Docker недоступно','unhealthy':'неисправна','restarting':'перезапускается','starting':'запускается','dead':'аварийно остановлена','paused':'приостановлена'}
for number,item in enumerate(json.load(open(sys.argv[1])),1):
 print(f"  {number:2}  {item['name']} · {item['domain']} · {states.get(item['status'],item['status'])}")
print('   0  Назад')
PY
    choice=$(ask_menu_choice "$count") || return $?
    [[ $choice != 0 ]] || return 1
    PAGE_ID=$(python3 - "$WORK/managed-pages.json" "$choice" <<'PY'
import json,sys
print(json.load(open(sys.argv[1]))[int(sys.argv[2])-1]['id'])
PY
    )
}
domain_plan_value() {
    python3 - "$DOMAIN_PLAN" "$1" <<'PY'
import json,sys
value=json.load(open(sys.argv[1])).get(sys.argv[2],'')
print(value if isinstance(value,str) else json.dumps(value))
PY
}
manage_component_action() {
    local requested_component=${COMPONENT:-panel} requested_domain=${DOMAIN:-${NODE_DOMAIN:-}} method
    local -a options=()
    [[ $requested_component != subscription-page ]] || select_managed_page || return $?
    [[ -z $PAGE_ID ]] || options=(--page-id "$PAGE_ID")
    if [[ $ACTION == show-config ]]; then
        python3 -I "$HELPER_ROOT/management.py" info --root "$ROOT" --component "$requested_component" "${options[@]}"
        return
    fi
    if ! $NODE_MIGRATION_TLS; then
        requested_domain=$(ask_confirmed_domain 'Новый домен (без https:// и пути)' "$requested_domain") || return $?
        confirm "Сменить домен $requested_component на $requested_domain"
    elif [[ -n $TLS_METHOD ]]; then options+=(--tls-method "$TLS_METHOD"); fi
    if [[ $requested_component == node && -z $PANEL_IP ]] && ! $NODE_MIGRATION_TLS; then
        PANEL_IP=$(python3 -I "$HELPER_ROOT/node_firewall.py" owned-panel --owner-root "$ROOT") || return $?
    fi
    if [[ $requested_component == node && -z $PANEL_IP ]]; then options+=(--no-firewall); fi
    if [[ $requested_component == node && -n $NODE_SITE_MODE ]]; then
        options+=(--site-mode "$NODE_SITE_MODE" --site-port "${NODE_SITE_PORT:-443}" --inbound-port "${NODE_INBOUND_PORT:-8443}")
        if $NODE_SITE_LOOPBACK; then
            options+=(--site-loopback)
        elif [[ $NODE_SITE_MODE == standalone && $NODE_SITE_LOOPBACK_CHOICE == no ]]; then
            options+=(--no-site-loopback)
        fi
        if $NODE_HTTP_REDIRECT; then options+=(--site-http-redirect); fi
    fi
    DOMAIN_PLAN=$(python3 -I "$HELPER_ROOT/management.py" prepare --root "$ROOT" --component "$requested_component" --domain "$requested_domain" "${options[@]}") || return $?
    info "Копия настроек: ${DOMAIN_PLAN%/plan.json}"
    method=$(domain_plan_value method) || return $?
    [[ -z $TLS_METHOD || $TLS_METHOD == "$method" ]] || die 'При смене домена сохраняется способ TLS. Для другого способа сначала настройте сертификат отдельно.'
    TLS_METHOD=$method
    PROJECT=$(domain_plan_value project) || return $?; DEPLOY=$(domain_plan_value directory) || return $?
    COMPONENT=$(domain_plan_value tlsComponent) || return $?; DOMAIN=$(domain_plan_value certificateDomain) || return $?
    PROXY=caddy; NODE_DOMAIN=''; [[ $COMPONENT != node ]] || NODE_DOMAIN=$DOMAIN
    STATE="$WORK/domain-state.json"; domain_plan_value tlsState > "$STATE" || return $?
    SUBSCRIPTION_URLS=$(domain_plan_value certificateSubscriptions) || return $?
    SUBSCRIPTION_PAGE=false; [[ -z $SUBSCRIPTION_URLS ]] || SUBSCRIPTION_PAGE=true
    if [[ $TLS_METHOD == auto || $TLS_METHOD == http ]]; then check_dns "$requested_domain" || return 1; fi
    if [[ $TLS_METHOD == existing ]]; then
        [[ -n $CERT_FILE ]] || CERT_FILE=$(ask_required 'Сертификат для нового домена: путь к fullchain.pem') || return $?
        [[ -n $KEY_FILE ]] || KEY_FILE=$(ask_required 'Приватный ключ: путь к privkey.pem') || return $?
    elif [[ $TLS_METHOD != auto ]]; then
        if [[ -z $EMAIL ]]; then
            while true; do
                EMAIL=$(ask_required "Email для Let's Encrypt") || return $?
                [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] && break
                printf '  Некорректный email, повторите ввод.\n' >&2
            done
        fi
        [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die 'Некорректный email'
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            DNS_CREDENTIALS=${DNS_CREDENTIALS:-$ROOT/acme/$PROJECT/dns.ini}
            [[ -f $DNS_CREDENTIALS ]] || DNS_CREDENTIALS=$(ask_required 'Путь к INI DNS-провайдера (права 600)') || return $?
        fi
        if [[ $TLS_METHOD == http ]]; then
            python3 -I "$HELPER_ROOT/management.py" stop-proxy --root "$ROOT" --plan "$DOMAIN_PLAN" || return $?
        fi
        obtain_certificate || return $?
    fi
    local -a certificate=()
    [[ $TLS_METHOD == auto ]] || certificate=(--certificate "$CERT_FILE" --key "$KEY_FILE")
    info 'Применяем адрес и проверяем готовность приложений.'
    python3 -I "$HELPER_ROOT/management.py" apply --root "$ROOT" --plan "$DOMAIN_PLAN" "${certificate[@]}" || return $?
    if [[ $TLS_METHOD != auto ]]; then
        STATE="$ROOT/registry/$COMPONENT.json"
        schedule_certificate_renewal || return $?
    fi
    info 'Проверяем новый HTTPS-адрес (до 2 минут для работающего Caddy).'
    python3 -I "$HELPER_ROOT/management.py" complete --root "$ROOT" --plan "$DOMAIN_PLAN" || return $?
    info "Новый домен: https://$requested_domain"
    [[ $requested_component != node ]] || info 'Обновите адрес и SNI этой ноды в хостах панели; существующие ссылки клиента сами домен не меняют.'
    DOMAIN_PLAN=''
}
node_migration_wizard() {
    local previous choice
    [[ $ACTION == migrate-remnawave-node ]] || return 0
    PORT=$(get apiPort)
    info "Сохраняем ключ панели, порт API $PORT, конфигурацию Xray и данные ноды."
    previous=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("nodeDomain", ""))' "$STATE")
    if [[ -n $previous && -z $NODE_DOMAIN$TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_SITE_MODE$NODE_SITE_PORT$NODE_INBOUND_PORT ]]; then
        if [[ ! -t 0 ]] || $YES; then return 0; fi
        choice=$(ask_yes_no "TLS/XHTTP уже настроен для $previous. Изменить настройки?") || return $?
        [[ $choice == yes ]] || return 0
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$previous") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    elif [[ -n $NODE_DOMAIN ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$NODE_DOMAIN") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    elif [[ -n $previous ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$previous") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    fi
    certificate_wizard || return $?
    if [[ -n $NODE_DOMAIN ]]; then
        NODE_MIGRATION_TLS=true
        certificate_preflight || return $?
        dns_preflight || return $?
    fi
}
node_migration_finish() {
    [[ $ACTION == migrate-remnawave-node ]] || return 0
    if [[ -z $PANEL_IP ]]; then
        node_acl_without_panel || return $?
        local renewal_project
        renewal_project=$(get project) || return $?
        if [[ -n $renewal_project ]]; then
            python3 -I "$HELPER_ROOT/node_firewall.py" detach-renewal --owner-root "$ROOT" --project "$renewal_project" || return $?
        fi
    fi
    if $NODE_MIGRATION_TLS; then
        local ACTION=change-domain DOMAIN=$NODE_DOMAIN
        info 'Нода перенесена. Настраиваем сайт и TLS/XHTTP с сохранением её данных.'
        if ! manage_component_action; then
            printf 'Перенос ноды завершён, но настройка TLS/XHTTP не завершена. Нода и исходные данные сохранены; подробности в журнале.\n' >&2
            return 1
        fi
        STATE="$ROOT/registry/node.json"; load_state
    fi
    node_acl
}
configure_node_site() {
    COMPONENT=node
    installed_helper; lock_operation
    STATE="$ROOT/registry/node.json"
    [[ -f $STATE && ! -L $STATE ]] || die 'Нода не зарегистрирована'
    load_state; assert_not_uninstalled
    if retired_installation node; then die 'Нода удалена. Сначала установите её заново; файлы сайта не изменены.'; fi
    local domain id status running=false
    domain=$(get nodeDomain)
    [[ -n $domain && " ${EXTRAS[*]} " == *' node-nginx '* ]] || die 'Сначала настройте домен и сайт selfsteal для ноды'
    confirm 'Заменить сайт случайным вариантом? Текущие файлы сохранятся в резервной копии'
    if ! id=$(compose ps --all --quiet node-nginx); then die 'Не удалось проверить состояние сайта. Файлы не изменены.'; fi
    if [[ -n $id ]]; then
        if ! status=$(docker inspect --format '{{.State.Running}}' "$id"); then die 'Не удалось проверить контейнер сайта. Файлы не изменены.'; fi
        case "$status" in true) running=true;; false) ;; *) die 'Неизвестное состояние контейнера сайта. Файлы не изменены.';; esac
    fi
    python3 -I "$HELPER_ROOT/node_site.py" --directory "$DEPLOY" --domain "$domain" --template random --replace --backup-root "$ROOT/backups/node-sites" > "$WORK/node-site-result.json"
    if $running; then
        if ! compose up -d --no-deps --no-build --pull never --force-recreate node-nginx || ! compose exec -T node-nginx nginx -t; then
            local -a rollback=()
            mapfile -t rollback < <(python3 - "$WORK/node-site-result.json" <<'PY'
import json,sys
result=json.load(open(sys.argv[1]))
if result.get('backup') and result.get('generation'):
    print(result['backup'])
    print(result['generation'])
PY
            )
            if ((${#rollback[@]} == 2)) && python3 -I "$HELPER_ROOT/node_site.py" --directory "$DEPLOY" --restore "${rollback[0]}" --expected-generation "${rollback[1]}" --backup-root "$ROOT/backups/node-sites" > "$WORK/node-site-rollback.json"; then
                if compose up -d --no-deps --no-build --pull never --force-recreate node-nginx && compose exec -T node-nginx nginx -t; then
                    info 'Новый сайт не запущен; предыдущий сайт восстановлен.'
                else info 'Предыдущие файлы восстановлены. Nginx не запущен; проверьте Docker и журнал.'; fi
            else info 'Не удалось перезапустить сайт. Проверьте журнал и сохранённую резервную копию.'; fi
            return 1
        fi
    fi
    python3 - "$WORK/node-site-result.json" <<'PY'
import json,sys
result=json.load(open(sys.argv[1]))
print('  Сайт обновлён. Файлы: '+result['directory'])
if result.get('backup'): print('  Предыдущий сайт: '+result['backup'])
PY
}
main() {
    local result
    parse_args "$@" || { result=$?; [[ $result == 10 ]] && return 0; return "$result"; }
    if [[ -z $ACTION ]]; then
        interactive_menu "$@"
        return
    fi
    case "$ACTION" in manage-panel) COMPONENT=panel; component_menu;; manage-node) COMPONENT=node; component_menu;; esac
    [[ -n $ACTION ]] || return 0
    run_action
}
interactive_menu() {
    local choice
    local -a selection=()
    WORK=$(mktemp -d -t remnacust-menu.XXXXXXXX)
    touch "$WORK/.installer-owned"; trap cleanup EXIT
    while true; do
        ACTION=''; COMPONENT=''
        show_menu
        choice=$(ask_menu_choice 17) || return $?
        case "$choice" in
            1) ACTION=install-panel;;
            2) ACTION=install-node;;
            3) ACTION=install-subscription-page;;
            4) ACTION=upgrade-panel;;
            5) ACTION=upgrade-node;;
            6) ACTION=upgrade-subscription-page;;
            7) ACTION=migrate-remnawave-panel;;
            8) ACTION=migrate-remnawave-node;;
            9) ACTION=migrate-marzban-panel;;
            10) ACTION=migrate-remnawave-subscription-page;;
            11) ACTION=--check-release;;
            12) ACTION=status;;
            13) management_menu || return $?;;
            14) service_menu || return $?;;
            15) ACTION=uninstall-panel;;
            16) ACTION=uninstall-node;;
            17) ACTION=uninstall-subscription-page;;
            0) return 0;;
        esac
        [[ -n $ACTION ]] || { discard_pending_input; continue; }
        selection=("$ACTION")
        [[ -z $COMPONENT ]] || selection+=(--component "$COMPONENT")
        # A separate shell preserves errexit and confines exit/traps/locks to one action.
        if REMNACUST_MENU_COMPLETION_FD=3 bash "${BASH_SOURCE[0]}" "${selection[@]}" "$@" 3> "$WORK/menu-completed"; then
            [[ ! -s $WORK/menu-completed ]] || return 0
            discard_pending_input
            info 'Возврат в меню'
        else
            discard_pending_input
            info 'Действие не завершено. Исправьте указанную причину и повторите его в меню.'
        fi
    done
}
cleanup_backups_action() {
    installed_helper; lock_operation
    local -a cleanup_options=()
    [[ -z $COMPONENT ]] || cleanup_options=(--component "$COMPONENT")
    python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups "${cleanup_options[@]}"
}
run_action() {
    local result
    WORK=$(mktemp -d -t remnacust-installer.XXXXXXXX); touch "$WORK/.installer-owned"; trap cleanup EXIT
    start_operation_log
    if [[ $ACTION == --check-release ]]; then
        for result in curl python3 tar; do command -v "$result" >/dev/null || die "Нужен $result"; done
        [[ -n $VERSION ]] || VERSION=latest
        installed_helper
        TAG=$(resolve_release); fetch_source
        if [[ -n ${REMNACUST_RELEASE_INFO_FILE:-} ]]; then
            python3 - "$WORK/source" "$TAG" "$REMNACUST_RELEASE_INFO_FILE" "$HELPER_ROOT" "$HELPER_ENTRY" <<'PY'
import json,sys,os,subprocess
from pathlib import Path
source=Path(sys.argv[1]);sys.path.insert(0,sys.argv[4])
import helper_bundle
lock=json.loads((source/'component-sources.json').read_text())
entry=os.environ.get('REMNACUST_RELEASE_ENTRY_FILE')
if entry:
    own=Path(sys.argv[5]).read_bytes();raw=helper_bundle.read(Path(sys.argv[4])/helper_bundle.CONTRACT,32768)
    files=helper_bundle.read_files(Path(sys.argv[4]),raw)
    if helper_bundle.version_key(sys.argv[2].removeprefix('v'))>helper_bundle.version_key(helper_bundle.manifest(raw)['version']):
        own,raw,files=helper_bundle.source_bundle(source)
    script=helper_bundle.render(own,raw,files)
    subprocess.run(['bash','-n'],input=script,check=True)
    Path(entry).write_bytes(script);Path(entry).chmod(0o600)
Path(sys.argv[3]).write_text(json.dumps({'installerVersion':sys.argv[2].removeprefix('v'),'panelVersion':lock['panel']['version']}))
PY
        fi
        info "Выпуск $TAG проверен"; return 0
    fi
    case "$ACTION" in configure-node-site) COMPONENT=node;; *subscription-page) COMPONENT=subscription-page;; *panel|renew-panel-certificate) COMPONENT=panel;; *node|renew-node-certificate) COMPONENT=node;; esac
    case "$ACTION" in
        *subscription-page) ;;
        upgrade-*)
            if ! component_installed "$COMPONENT" && [[ -z $CONTAINER ]]; then
                die "$COMPONENT не установлен. Сначала install-$COMPONENT; для существующего Remnawave используйте migrate-remnawave-$COMPONENT с --directory или --container."
            fi;;
        install-*) assert_fresh_target;;
    esac
    [[ $EUID == 0 && $(uname -s) == Linux ]] || die 'Нужен root на Linux'
    update_system_packages || return $?
    case "$ACTION" in
        change-domain|show-config) installed_helper; lock_operation; manage_component_action;;
        configure-node-site) configure_node_site;;
        status|logs|start|stop|restart)
            if [[ $COMPONENT == subscription-page ]]; then
                PAGE_OPERATION=$ACTION; ACTION=manage-subscription-page; subscription_page_action
            else service_action; fi;;
        normalize-layout) installed_helper; lock_operation; python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --component "${COMPONENT:-panel}";;
        cleanup-backups) cleanup_backups_action;;
        install-subscription-page|upgrade-subscription-page|uninstall-subscription-page|manage-subscription-page|configure-subscription-page) subscription_page_action;;
        migrate-remnawave-subscription-page) migrate_subscription_page_action;;
        migrate-marzban-panel) migrate_marzban;;
        install-*|upgrade-*|migrate-*) deploy;;
        *) service_action;;
    esac
}

# Release validation and deployment functions are defined below.

resolve_release() {
    local endpoint
    if [[ $VERSION == latest ]]; then endpoint="latest?remnacust_check=$(python3 -c 'import uuid; print(uuid.uuid4().hex)')"
    else endpoint="tags/v${VERSION#v}"; fi
    download "https://api.github.com/repos/$REPO/releases/$endpoint" "$WORK/release.json" ||
        die "Релиз $VERSION недоступен в GitHub ($REPO). Проверьте публикацию релиза и сеть. Установка не изменена."
    python3 - "$WORK/release.json" "$REPO" "$VERSION" "$WORK/resolved.json" <<'PY'
import json, re, sys
release=json.load(open(sys.argv[1]))
repo, requested=sys.argv[2:4]
tag=release.get('tag_name','')
if not re.fullmatch(r'v\d+\.\d+\.\d+(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?',tag):
    raise SystemExit('Неподдерживаемый тег: нужен vMAJOR.MINOR.PATCH')
if release.get('draft') or (requested=='latest' and release.get('prerelease')):
    raise SystemExit('latest должен быть опубликованным стабильным выпуском')
if requested!='latest' and tag!='v'+requested.removeprefix('v'):
    raise SystemExit('Версия ответа GitHub не совпадает с выбранной')
assets={a['name']:a for a in release.get('assets',[]) if a.get('state')=='uploaded'}
runtime=f'remnacust-runtime-{tag}.tar.gz'
name=runtime if runtime in assets else f'remnacust-source-{tag}.tar.gz'
expected=f'https://github.com/{repo}/releases/download/{tag}/'
result={'tag':tag,'archive':name,'kind':'runtime' if name==runtime else 'source'}
for key, asset_name in [('source',name),('checksums','SHA256SUMS')]:
    asset=assets.get(asset_name,{})
    url=asset.get('browser_download_url','')
    if url!=expected+asset_name: raise SystemExit('Отсутствует готовый файл релиза: '+asset_name)
    result[key]=url
    if key=='source': result['digest']=asset.get('digest')
json.dump(result,open(sys.argv[4],'w'))
print(tag)
PY
}
json_value() { python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[sys.argv[2]])' "$WORK/resolved.json" "$1"; }
fetch_source() {
    local archive
    archive=$(json_value archive)
    download "$(json_value checksums)" "$WORK/SHA256SUMS"
    download "$(json_value source)" "$WORK/$archive"
    python3 - "$WORK" "$archive" "$REPO" "$HELPER_ROOT/images.py" <<'PY'
import hashlib,json,pathlib,re,sys,tarfile
root=pathlib.Path(sys.argv[1]);name=sys.argv[2]
lines=(root/'SHA256SUMS').read_text().splitlines()
matches=[line for line in lines if line.endswith('  '+name)]
if len(matches)!=1 or not re.fullmatch(r'[a-f0-9]{64}  '+re.escape(name),matches[0]):
    raise SystemExit('Нет однозначной SHA-256 суммы исходников')
hasher=hashlib.sha256()
with (root/name).open('rb') as stream:
    for chunk in iter(lambda: stream.read(1024*1024), b''): hasher.update(chunk)
actual=hasher.hexdigest()
if actual!=matches[0].split()[0]: raise SystemExit('SHA-256 исходников не совпадает')
digest=json.load(open(root/'resolved.json')).get('digest')
if digest and digest!='sha256:'+actual: raise SystemExit('SHA-256 не совпадает с метаданными GitHub')
destination=root/'source';destination.mkdir()
with tarfile.open(root/name) as archive:
    members=archive.getmembers()
    if len(members)>50000 or sum(m.size for m in members)>1024**3: raise SystemExit('Архив исходников слишком большой')
    paths=set()
    for m in members:
        p=pathlib.PurePosixPath(m.name)
        if p.is_absolute() or '..' in p.parts or not (m.isdir() or m.isfile()):
            raise SystemExit('Небезопасный путь или тип файла в архиве: '+m.name)
        if p in paths: raise SystemExit('Повторяющийся путь в архиве')
        paths.add(p)
    archive.extractall(destination, members=members, filter='data') if sys.version_info >= (3,12) else archive.extractall(destination,members=members)
kind=json.load(open(root/'resolved.json'))['kind']
required_files=['installer/installer.sh','installer/runtime.py','installer/database.cjs','installer/marzban.py','panel/backend/.env.sample']
required_files+=['installer/images.py','images.json','component-sources.json'] if kind=='runtime' else ['panel/Dockerfile','node/docker/Dockerfile','xray/core/core.go']
for required in required_files:
    if not (destination/required).is_file(): raise SystemExit('Неполный архив: '+required)
version=json.load(open(root/'resolved.json'))['tag'][1:]
if (destination/'VERSION').read_text().strip()!=version:
    raise SystemExit('VERSION не совпадает с тегом')
lock_path=destination/'component-sources.json'
lock=json.loads(lock_path.read_text()) if lock_path.is_file() else {}
if lock_path.is_file() and (not isinstance(lock,dict) or set(lock)!={'panel','node','core'}):
    raise SystemExit('Неверный список компонентов выпуска')
versions={}
for kind in ['panel','node','core']:
    entry=lock.get(kind,{})
    if not isinstance(entry,dict): raise SystemExit('Неверный компонент: '+kind)
    expected=entry.get('version',version)
    version_pattern=r'\d+\.\d+\.\d+'+(r'(?:\.\d+)?' if kind=='panel' else '')+r'(?:-[A-Za-z0-9]+(?:[.-][A-Za-z0-9]+)*)?'
    if not isinstance(expected,str) or not re.fullmatch(version_pattern,expected):
        raise SystemExit('Неверная версия компонента: '+kind)
    versions[kind]=expected
if json.load(open(root/'resolved.json'))['kind']=='runtime':
    import subprocess
    subprocess.run([sys.executable,sys.argv[4],'validate','--root',str(destination),
        '--tag','v'+version,'--assets',str(root/'release.json'),'--repository',sys.argv[3]],check=True)
    (root/'source.sha256').write_text(actual+'\n')
    raise SystemExit(0)
for package in ['panel/frontend','panel/backend','node','subscription-page/frontend','subscription-page/backend']:
    actual_version=json.load(open(destination/package/'package.json'))['version']
    expected=versions['node' if package=='node' else 'panel']
    if actual_version!=expected:
        raise SystemExit('Версия исходников не совпадает с закреплённым компонентом: '+package)
core=(destination/'xray/core/core.go').read_text()
numbers=[re.search(rf'Version_{axis}\s+byte\s*=\s*(\d+)',core) for axis in 'xyz']
if not all(numbers) or '.'.join(m.group(1) for m in numbers)!=versions['core'].split('-')[0]:
    raise SystemExit('Версия Xray не совпадает с закреплённым компонентом')
(root/'source.sha256').write_text(actual+'\n')
PY
}

choose_version() {
    if [[ -z $VERSION ]]; then
        if [[ -t 0 ]] && ! $YES; then VERSION=$(ask 'Версия установки' latest); else VERSION=latest; fi
    fi
    valid_version "$VERSION" || die 'Версия: latest или SemVer'
}
release_source() {
    choose_version
    installed_helper
    if [[ $ACTION == install-panel ]]; then DOMAIN=$(ask_confirmed_domain 'Домен панели' "$DOMAIN") || return $?; fi
    if [[ $ACTION == install-node && -n $NODE_DOMAIN && $NODE_DOMAIN_CONFIRMED != "$NODE_DOMAIN" ]]; then
        NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды' "$NODE_DOMAIN") || return $?
        NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN
    fi
    if [[ $ACTION == install-node && -z ${REMNACUST_NODE_SECRET:-} ]]; then
        ask_node_secret || return 1
    fi
    installed_helper
    prepare_helpers_install
    TAG=$(resolve_release)
    step "Проверка выпуска $TAG" fetch_source
    SOURCE="$WORK/source"
    bash -n "$SOURCE/installer/installer.sh"
    [[ -f $SOURCE/images.json ]] || die 'В этом старом выпуске нет готовых Docker-образов. Выберите latest; сборка на сервере отключена.'
    python3 "$HELPER_ROOT/images.py" select --root "$SOURCE" --tag "$TAG" --assets "$WORK/release.json" \
        --repository "$REPO" --component "$COMPONENT" --architecture "$(dpkg --print-architecture)" > "$WORK/image.json"
    IMAGE=$(image_field image)
    COMPONENT_VERSION=$(image_field version)
}
installed_helper() {
    [[ -z $HELPER_ROOT ]] || return 0
    HELPER_ROOT=$(python3 -I - "$ENTRY_SCRIPT_PATH" "$WORK" "$HELPER_BUNDLE_SHA256" <<'PY'
import base64,gzip,hashlib,io,json,pathlib,re,sys,tarfile
entry=pathlib.Path(sys.argv[1]).resolve();body=entry.read_bytes().replace(b'\r\n',b'\n');work=pathlib.Path(sys.argv[2]);expected=sys.argv[3]
destination=work/('helpers-'+expected);contract='helper-contract.json';footer=b'\n# REMNACUST_HELPERS_V1\n';cache=pathlib.Path('/usr/local/lib/remnacust-installer/helpers')
def read(path,limit):
    if path.is_symlink() or not path.is_file():raise ValueError('not a regular helper')
    with path.open('rb') as stream:data=stream.read(limit+1)
    if len(data)>limit:raise ValueError('helper too large')
    return data.replace(b'\r\n',b'\n')
def module(raw,code):
    if hashlib.sha256(raw).hexdigest()!=expected:raise ValueError('helper manifest mismatch')
    item=json.loads(raw)['files']['helper_bundle.py']
    if len(code)!=item['bytes'] or hashlib.sha256(code).hexdigest()!=item['sha256']:raise ValueError('helper verifier mismatch')
    namespace={'__name__':'verified_helper_bundle','__file__':'<verified helper_bundle.py>'}
    exec(compile(code,namespace['__file__'],'exec'),namespace)
    return namespace
def finish(raw,files,verified):
    verified['snapshot'](body,raw,files,destination)
    saved=work/('helper-entry-'+expected+'.sh');saved.write_bytes(body);saved.chmod(0o600)
    print(destination);raise SystemExit(0)
hints=re.findall(rb'(?m)^# CACHE ([a-f0-9]{64}(?:-[a-f0-9]{32})?)$',body)
locations=[entry.parent]+([cache/hints[0].decode()] if len(hints)==1 else [])+[cache/expected]
for location in locations:
    try:
        raw=read(location/contract,32768);verified=module(raw,read(location/'helper_bundle.py',2*1024*1024))
        finish(raw,verified['read_files'](location,raw,source=location==entry.parent and location.name=='installer'),verified)
    except (OSError,ValueError,KeyError,TypeError):pass
try:
    tail=body.split(footer)[1]
    encoded=b''.join(line[7:] for line in tail.splitlines() if line.startswith(b'# DATA '))
    if not encoded or len(encoded)>6*1024*1024:raise ValueError('invalid helper payload')
    with gzip.GzipFile(fileobj=io.BytesIO(base64.b64decode(encoded,validate=True))) as stream:data=stream.read(16*1024*1024+1)
    if len(data)>16*1024*1024:raise ValueError('helper payload too large')
    files={}
    with tarfile.open(fileobj=io.BytesIO(data),mode='r:') as archive:
        members=archive.getmembers()
        if len(members)>33:raise ValueError('too many helpers')
        for member in members:
            if not member.isfile() or member.size>2*1024*1024 or '/' in member.name or '\\' in member.name or member.name in files:raise ValueError('unsafe helper payload')
            files[member.name]=archive.extractfile(member).read()
    raw=files.pop(contract);verified=module(raw,files['helper_bundle.py']);finish(raw,files,verified)
except Exception:pass
raise SystemExit('Не найден проверенный комплект помощников этого скрипта. Используйте installer.sh из выпуска или полный каталог исходников; данные не изменены.')
PY
    ) || return $?
    HELPER="$HELPER_ROOT/runtime.py"
    HELPER_ENTRY="$WORK/helper-entry-$HELPER_BUNDLE_SHA256.sh"
}
prepare_helpers_install() {
    installed_helper
    [[ -z $INSTALLED_HELPER_ROOT ]] || return 0
    INSTALLED_HELPER_ROOT=$(python3 -I "$HELPER_ROOT/helper_bundle.py" install --entry "$HELPER_ENTRY" --cohort "$HELPER_ROOT" \
        --cache-root "${1:-/usr/local/lib/remnacust-installer/helpers}" --output "$WORK/installer-entry.sh")
}
lock_operation() {
    command -v flock >/dev/null || die 'Нужен util-linux (flock)'
    mkdir -p "$ROOT/registry"
    exec 9>"$ROOT/.installer.lock"
    flock -n 9 || die 'Другой установщик уже работает'
}
database_environment() {
    python3 - "$WORK/container.before.json" "$WORK/database.env" <<'PY'
import json,pathlib,sys
c=json.load(open(sys.argv[1]))[0];e=dict(x.split('=',1) for x in c['Config']['Env'] if '=' in x)
values={k:e[k] for k in ['DATABASE_URL','APP_SECRET'] if k in e}
if any('\n' in v or '\r' in v for v in values.values()):raise SystemExit('Unsupported database environment')
pathlib.Path(sys.argv[2]).write_text(''.join(k+'='+v+'\n' for k,v in values.items()))
PY
    python3 - "$WORK/container.before.json" "$WORK/database-networks.txt" <<'PY'
import json,pathlib,sys
c=json.load(open(sys.argv[1]))[0]
networks=c.get('NetworkSettings',{}).get('Networks') or {}
pathlib.Path(sys.argv[2]).write_text(''.join(name+'\n' for name in networks))
PY
    local network
    local -a ids=()
    : > "$WORK/database-peer-ids.txt"
    while IFS= read -r network; do
        docker ps --quiet --filter "network=$network" >> "$WORK/database-peer-ids.txt"
    done < "$WORK/database-networks.txt"
    mapfile -t ids < <(sort -u "$WORK/database-peer-ids.txt")
    if ((${#ids[@]})); then
        docker inspect "${ids[@]}" | python3 -c '
import json,sys
peers=json.load(sys.stdin)
json.dump([{"Id":c.get("Id"),"Name":c.get("Name"),
           "State":{"Running":c.get("State",{}).get("Running")},
           "NetworkSettings":{"Networks":c.get("NetworkSettings",{}).get("Networks") or {}}}
          for c in peers],sys.stdout)
' > "$WORK/network-containers.json"
    else printf '[]\n' > "$WORK/network-containers.json"; fi
    helper database-network --inspect "$WORK/container.before.json" --roles "$WORK/network-containers.json" \
        --network "${REMNACUST_DATABASE_NETWORK:-}" --target "$WORK/database.network"
}
database_run() {
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --entrypoint node "$IMAGE" - "$@" < "$(dirname "$HELPER")/database.cjs"
}
verify_database() {
    # The verified helper script and the snapshot use separate input channels.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --mount "type=bind,src=$(dirname "$HELPER")/database.cjs,dst=/tmp/verify.cjs,readonly" \
        --entrypoint node "$IMAGE" /tmp/verify.cjs verify < "$BACKUP/fingerprints.json"
}
check_writers() {
    local -a ids=(); mapfile -t ids < <(docker ps --quiet)
    ((${#ids[@]})) || return 0
    docker inspect "${ids[@]}" > "$WORK/running-containers.json"
    python3 - "$WORK/running-containers.json" "$WORK/container.before.json" "$PROJECT" <<'PY'
import json,sys
env=lambda c:dict(s.split('=',1) for s in c['Config'].get('Env',[]) if '=' in s)
database=env(json.load(open(sys.argv[2]))[0]).get('DATABASE_URL')
for c in json.load(open(sys.argv[1])):
 if database and env(c).get('DATABASE_URL')==database and (c['Config'].get('Labels') or {}).get('com.docker.compose.project')!=sys.argv[3]:
  raise SystemExit('Found an external application using this database; stop it before migration')
PY
}
backup_hashes() {
    helper hash-backup --directory "$BACKUP"
}
validate_node_key() {
    python3 - "$WORK/node-check.env" <<'PY'
import os,pathlib,sys
pathlib.Path(sys.argv[1]).write_text('SECRET_KEY='+os.environ['REMNACUST_NODE_SECRET']+'\n')
PY
    docker run --rm -i --env-file "$WORK/node-check.env" --entrypoint node "$IMAGE" - <<'JS'
const crypto=require('node:crypto');
try {
 const p=JSON.parse(Buffer.from(process.env.SECRET_KEY,'base64').toString());
 const ca=new crypto.X509Certificate(p.caCertPem),cert=new crypto.X509Certificate(p.nodeCertPem);
 const key=crypto.createPrivateKey(p.nodeKeyPem);crypto.createPublicKey(p.jwtPublicKey);
 if (!ca.verify(ca.publicKey)||!cert.verify(ca.publicKey)||!cert.checkPrivateKey(key)||Date.parse(cert.validTo)<Date.now()||Date.parse(cert.validFrom)>Date.now()||Date.parse(ca.validTo)<Date.now())throw Error();
}catch{console.error('Invalid or expired node certificate package');process.exit(1)}
JS
}
backup_password_wizard() {
    local password=${REMNACUST_BACKUP_PASSWORD:-} repeated
    while true; do
        if [[ -z $password && -t 0 ]]; then
            printf '  Защита резервных копий · 16–256 символов без пробелов. Enter — создать пароль автоматически.\n' >&2
            IFS= read -r -s -p 'Пароль резервных копий: ' password || return 1
            printf '\n' >&2
            if [[ -n $password ]]; then
                IFS= read -r -s -p 'Повторите пароль: ' repeated || return 1
                printf '\n' >&2
                if [[ $password != "$repeated" ]]; then
                    printf '  Пароли не совпадают.\n' >&2; password=''; continue
                fi
            fi
        fi
        if [[ -z $password ]]; then password=$(python3 -c 'import secrets; print(secrets.token_urlsafe(32))'); fi
        if REMNACUST_BACKUP_PASSWORD="$password" python3 - "$WORK/backup-password.txt" <<'PY'
import os,re,sys
password=os.environ['REMNACUST_BACKUP_PASSWORD']
if not re.fullmatch(r'[\x21-\x7e]{16,256}',password): raise SystemExit(1)
fd=os.open(sys.argv[1],os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600)
with os.fdopen(fd,'w') as file: file.write(password)
PY
        then break; fi
        [[ -t 0 && -z ${REMNACUST_BACKUP_PASSWORD:-} ]] || die 'Пароль резервных копий должен содержать 16–256 символов ASCII без пробелов'
        printf '  Нужно 16–256 символов ASCII без пробелов.\n' >&2; password=''
    done
    unset REMNACUST_BACKUP_PASSWORD
}
initialize_panel_backups() {
    local encrypted
    # Fresh Compose has an image only, so run never builds it; refuse any pull here.
    compose run --rm --no-deps --pull never -T --entrypoint node \
        -v "$DEPLOY/backup-password.txt:/run/remnacust-backup-password:ro" "$(get mainService)" - \
        > "$WORK/backup-envelope" <<'JS'
const fs = require('node:fs');
const crypto = require('node:crypto');
const path = require('node:path');
try {
    const password = fs.readFileSync('/run/remnacust-backup-password');
    if (!/^[\x21-\x7e]{16,256}$/.test(password.toString()) || !process.env.APP_SECRET) throw Error();
    const directory = process.env.XERA_BACKUPS_DIR || '/opt/app/backups';
    if (!fs.lstatSync(directory).isDirectory()) throw Error();
    fs.chmodSync(directory, 0o700);
    const salt = crypto.randomBytes(16);
    const derived = crypto.scryptSync(password, salt, 32);
    fs.writeFileSync(path.join(directory, '.backup-key'), Buffer.concat([salt, derived]), {flag: 'wx', mode: 0o600});
    const key = crypto.createHmac('sha256', process.env.APP_SECRET).update('xera-keyring-v1').digest();
    const iv = crypto.randomBytes(12);
    const cipher = crypto.createCipheriv('aes-256-gcm', key, iv);
    const ciphertext = Buffer.concat([cipher.update(password), cipher.final()]);
    process.stdout.write('xera1:' + Buffer.concat([iv, cipher.getAuthTag(), ciphertext]).toString('base64'));
    password.fill(0); derived.fill(0); key.fill(0);
} catch {
    console.error('Не удалось подготовить защиту резервных копий. Проверьте доступ к тому backups.');
    process.exitCode = 1;
}
JS
    encrypted=$(cat "$WORK/backup-envelope")
    [[ $encrypted =~ ^xera1:[A-Za-z0-9+/=]+$ ]] || return 1
    # Override a sample value without putting the password in arguments or the log.
    sed -i '/^XERA_BACKUP_PASSWORD_ENC=/d' "$DEPLOY/.env"
    printf '\nXERA_BACKUP_PASSWORD_ENC=%s\n' "$encrypted" >> "$DEPLOY/.env"
}

panel_net_admin_wizard() {
    [[ $COMPONENT == panel ]] || return 0
    if [[ -t 0 ]] && ! $YES && ! $PANEL_NET_ADMIN_SET; then
        info 'NET_ADMIN разрешает управление сетью внутри контейнера панели.'
        info 'Для сетевых ограничений и закрытия соединений разрешите NET_ADMIN на нодах при их установке.'
        local choice
        choice=$(ask_yes_no 'Добавить NET_ADMIN контейнеру панели?') || return $?
        PANEL_NET_ADMIN=false; [[ $choice != yes ]] || PANEL_NET_ADMIN=true
        PANEL_NET_ADMIN_SET=true
    fi
    if $PANEL_NET_ADMIN && ! python3 "$HELPER" --help | grep -q -- '--panel-net-admin'; then
        die 'Этот выпуск не поддерживает выбор NET_ADMIN панели. Выберите latest.'
    fi
}

node_effective_net_admin() {
    local id=${1:-${CONTAINER:-}}
    if [[ -z ${1:-} && -n ${WORK:-} && -f $WORK/container.before.json ]]; then
        id=$(python3 -c 'import json,sys;v=json.load(open(sys.argv[1]));print((v[0] if isinstance(v,list) else v).get("Id",""))' "$WORK/container.before.json") || return 1
    fi
    [[ -n $id ]] || return 1
    # Read the effective capability of an actual process in this container.
    timeout 10 docker exec "$id" node -e 'const fs=require("node:fs");const m=fs.readFileSync("/proc/self/status","utf8").match(/^CapEff:\s*([a-f0-9]+)/mi);if(!m)process.exit(2);process.stdout.write((BigInt("0x"+m[1])&(1n<<12n))!==0n?"yes":"no")' 2>/dev/null
}
node_net_admin_wizard() {
    [[ $COMPONENT == node ]] || return 0
    local choice enabled=no effective=unknown
    if [[ -n ${1:-} ]]; then
        enabled=$(helper node-capability --source "$1" --state "$STATE")
        effective=$(node_effective_net_admin) || effective=unknown
        if [[ $effective == yes ]]; then
            if [[ $enabled != yes ]]; then
                helper node-capability --source "$1" --state "$STATE" --key enable >/dev/null
            fi
            info 'NET_ADMIN ноды включён; право сохранится после обновления.'
            NODE_NET_ADMIN=true
            return 0
        fi
        if [[ $enabled == yes ]]; then
            info 'NET_ADMIN указан в Compose, но фактическое право контейнера не подтверждено.'
        fi
        NODE_NET_ADMIN=false
    fi
    if $PANEL_NET_ADMIN_SET; then
        NODE_NET_ADMIN=$PANEL_NET_ADMIN
    elif [[ -t 0 ]] && ! $YES; then
        info 'NET_ADMIN нужен для сетевых ограничений и принудительного закрытия соединений. Без него эти возможности ограничены.'
        choice=$(ask_yes_no 'Добавить NET_ADMIN контейнеру ноды?') || return $?
        NODE_NET_ADMIN=false; [[ $choice != yes ]] || NODE_NET_ADMIN=true
    fi
    if [[ -n ${1:-} ]] && $NODE_NET_ADMIN; then
        helper node-capability --source "$1" --state "$STATE" --key enable >/dev/null
        NODE_NET_ADMIN_ADDED=true
    fi
}


subscription_panel_endpoint() {
    local endpoint=${PAGE_PANEL_URL:-} choice
    if [[ -z $endpoint && -f $ROOT/registry/panel.json ]]; then
        endpoint=auto
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no 'Использовать локальную панель для страницы подписки?' y) || return $?
            [[ $choice == yes ]] || endpoint=''
        fi
    fi
    while true; do
        [[ -n $endpoint ]] || endpoint=$(ask_required 'HTTPS адрес панели') || return $?
        if [[ $endpoint == auto ]]; then printf auto; return; fi
        if ! endpoint=$(python3 -I "$HELPER_ROOT/subscription_pages.py" panel-url --root "$ROOT" --panel-url "$endpoint"); then
            [[ -t 0 ]] && ! $YES || return 1
            printf '  Укажите HTTPS адрес панели без пути, пароля и параметров.\n' >&2
            endpoint=''; continue
        fi
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no "Использовать панель $endpoint?" y) || return $?
            if [[ $choice != yes ]]; then endpoint=''; continue; fi
        fi
        printf '%s' "$endpoint"; return
    done
}
subscription_page_token() {
    local endpoint=$1 token_file=$2
    if [[ -n $PAGE_TOKEN_FILE ]]; then
        python3 -I "$HELPER_ROOT/subscription_pages.py" token-file --root "$ROOT" --token-file "$PAGE_TOKEN_FILE" --target "$token_file" || return $?
    elif [[ -n ${REMNACUST_SUBSCRIPTION_TOKEN:-} ]]; then
        printf '%s' "$REMNACUST_SUBSCRIPTION_TOKEN" > "$token_file"
    elif [[ $endpoint == auto ]]; then
        local panel_id
        panel_id=$(python3 -I - "$ROOT/registry/panel.json" "$HELPER_ROOT" <<'PY'
import json,sys
sys.path.insert(0,sys.argv[2])
from subscription_pages import inspect
s=json.load(open(sys.argv[1]));c=inspect({**s,'service':s['mainService']})
if not c or not c.get('State',{}).get('Running'):raise SystemExit('Локальная панель не запущена')
print(c['Id'])
PY
        )
        local reuse_env="$WORK/subscription-reuse.env"
        python3 -I "$HELPER_ROOT/subscription_pages.py" reuse-token-env --root "$ROOT" --directory "$DEPLOY" --project "$PROJECT" --token-file "$reuse_env"
        docker exec -i --env-file "$reuse_env" --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$(python3 -c 'import uuid;print(uuid.uuid4())')" "$panel_id" node - < "$HELPER_ROOT/subscription.cjs" > "$token_file"
        rm -f -- "$reuse_env"
    else
        if [[ -t 0 ]]; then
            local token
            while true; do
                read -r -s -p 'API-токен с правами страницы подписки: ' token || return 1
                printf '\n' >&2
                [[ -z $token ]] || break
                info 'Пустой токен: повторите ввод.'
            done
            printf '%s' "$token" > "$token_file"; unset token
        else die 'Нужен REMNACUST_SUBSCRIPTION_TOKEN или локальная панель (--panel-url auto)'; fi
    fi
    chmod 600 "$token_file"
}

migrate_subscription_page_action() {
    installed_helper
    local script="$HELPER_ROOT/subscription_pages.py" count index=1 selected_container needs_connection endpoint token_file result
    local -a selectors=() connection_options=()
    [[ -z $CONTAINER ]] || selectors+=(--container "$CONTAINER")
    [[ -z $DIRECTORY ]] || selectors+=(--directory "$DIRECTORY")
    [[ -z $COMPOSE_FILE$PROJECT ]] || die 'Выберите существующую страницу через --container или --directory; её Compose-проект сохраняется.'
    python3 -I "$script" migration-candidates --root "$ROOT" "${selectors[@]}" > "$WORK/page-migration-candidates.json" || return $?
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1]))))' "$WORK/page-migration-candidates.json")
    if ((count == 0)); then
        [[ -z $CONTAINER$DIRECTORY ]] || die 'Указанный источник не распознан; его контейнеры и файлы не изменены. Проверьте --container/--directory либо выберите install-subscription-page для новой установки.'
        info 'Страница для переноса не найдена. Открываем мастер установки: укажите панель, API-токен, домен и порт. Существующие контейнеры и файлы не перезаписываются.'
        ACTION=install-subscription-page
        subscription_page_action
        return $?
    fi
    lock_operation
    python3 - "$WORK/page-migration-candidates.json" <<'PYMIGRATE'
import json,sys
for number,item in enumerate(json.load(open(sys.argv[1])),1):
    print(f"  {number}. {item['project']}/{item['service']} · {item['directory']}")
PYMIGRATE
    if ((count > 1)); then
        [[ -t 0 ]] || die 'Найдено несколько страниц; укажите точный --container или --directory.'
        while true; do
            index=$(ask_required 'Номер страницы для переноса') || return $?
            if [[ $index =~ ^[0-9]{1,3}$ ]] && ((10#$index >= 1 && 10#$index <= count)); then index=$((10#$index)); break; fi
            printf '  Выберите номер от 1 до %s.\n' "$count" >&2
        done
    fi
    selected_container=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))[int(sys.argv[2])-1]["container"])' "$WORK/page-migration-candidates.json" "$index")
    needs_connection=$(python3 -c 'import json,sys;print("yes" if json.load(open(sys.argv[1]))[int(sys.argv[2])-1].get("needsConnection") else "no")' "$WORK/page-migration-candidates.json" "$index")
    prepare_host; choose_version
    confirm "Перенести выбранную страницу подписки на Remnacust ($VERSION); подключение к панели и настройки сохраняются"
    release_source; select_subscription_image
    step 'Готовый образ сайта подписки' prepare_subscription_image
    if [[ $needs_connection == yes || -n $PAGE_PANEL_URL$PAGE_TOKEN_FILE ]]; then
        info 'Укажите подключение страницы к панели; изменения будут применены только после проверки адреса и API-токена.'
        endpoint=$(subscription_panel_endpoint) || return $?
        token_file="$WORK/page-migration-token.txt"
        subscription_page_token "$endpoint" "$token_file" || return $?
        connection_options=(--panel-url "$endpoint" --token-file "$token_file")
    fi
    result=0
    step 'Перенос страницы подписки' python3 -I "$script" migrate --root "$ROOT" --container "$selected_container" --image "$SUBSCRIPTION_IMAGE" --version "$SUBSCRIPTION_IMAGE_VERSION" --release "$TAG" "${connection_options[@]}" || result=$?
    [[ -z ${token_file:-} ]] || rm -f -- "$token_file"
    ((result == 0)) || return "$result"
    install_cli
    info 'Страница перенесена. Домен, API-токен, сети, тома и состояние запуска сохранены. Панель не обновлялась.'
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}

subscription_page_action() {
    local script choice token_file endpoint
    if [[ $ACTION == uninstall-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для удаления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation
        installed_helper
        select_managed_page || return $?
        info 'Удаляется только выбранная страница и её отдельный proxy, если он принадлежит этой странице. Панель, БД, настройки и тома сохраняются.'
        confirm "Удалить страницу подписки $PAGE_ID"
        local archive
        archive=$(python3 -I "$HELPER_ROOT/subscription_pages.py" uninstall --root "$ROOT" --page-id "$PAGE_ID") || return $?
        info "Страница подписки удалена. Настройки сохранены на месте; копия Compose: $archive"
        return
    fi
    if [[ $ACTION == configure-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для настройки нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation; installed_helper
        select_managed_page || return $?
        local info_file="$WORK/page-connection-info.json"
        python3 -I "$HELPER_ROOT/subscription_pages.py" connection-info --root "$ROOT" --page-id "$PAGE_ID" > "$info_file" || return $?
        DEPLOY=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["directory"])' "$info_file")
        PROJECT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["project"])' "$info_file")
        endpoint=$(subscription_panel_endpoint) || return $?
        confirm 'Сменить панель и API-токен страницы подписки; при ошибке сохранить прежнее подключение'
        token_file="$WORK/subscription-token.txt"
        subscription_page_token "$endpoint" "$token_file" || return $?
        python3 -I "$HELPER_ROOT/subscription_pages.py" configure --root "$ROOT" --page-id "$PAGE_ID" --panel-url "$endpoint" --token-file "$token_file" || return $?
        rm -f -- "$token_file"
        info 'Панель и токен страницы обновлены. Прежняя конфигурация сохранена в backups; состояние запуска страницы сохранено.'
        return
    fi
    if [[ $ACTION == manage-subscription-page ]]; then
        command -v python3 >/dev/null || die 'Для управления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation
        installed_helper
        script="$HELPER_ROOT/subscription_pages.py"
        [[ -f $script ]] || die 'Обновите установщик: управление страницами недоступно в старом выпуске'
        case "${PAGE_OPERATION:-list}" in list|status|logs|start|stop|restart) ;; *) die 'Действие страницы: list, status, logs, start, stop, restart';; esac
        if [[ ${PAGE_OPERATION:-list} == list ]]; then
            python3 -I "$script" list --root "$ROOT"
            [[ -t 0 ]] || return 0
            select_managed_page || return $?
            COMPONENT=subscription-page
            component_menu || return $?
            [[ -n $ACTION ]] || return 0
            if [[ $ACTION == change-domain || $ACTION == show-config ]]; then manage_component_action; return; fi
            if [[ $ACTION == uninstall-subscription-page || $ACTION == configure-subscription-page ]]; then subscription_page_action; return; fi
            PAGE_OPERATION=$ACTION
        fi
        if [[ -z $PAGE_ID ]]; then
            select_managed_page || return $?
        fi
        case "$PAGE_OPERATION" in status|logs) ;; *) confirm "$PAGE_OPERATION страницы $PAGE_ID";; esac
        python3 -I "$script" "$PAGE_OPERATION" --root "$ROOT" --page-id "$PAGE_ID"
        return
    fi
    if [[ $ACTION == install-subscription-page ]]; then
        installed_helper
        local target_project=${PROJECT:-remnacust-subscription-page} target_directory=${DIRECTORY:-$ROOT/subscription-page} existing
        if [[ -z $DIRECTORY && $target_project != remnacust-subscription-page ]]; then target_directory="$ROOT/subscription-pages/$target_project"; fi
        existing=$(python3 -I "$HELPER_ROOT/subscription_pages.py" existing-target --root "$ROOT" --directory "$target_directory" --project "$target_project") || return $?
        if [[ $existing != null ]]; then
            PAGE_ID=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["id"])' "$existing")
            python3 -c 'import json,sys;v=json.loads(sys.argv[1]);print("  Страница уже установлена: "+v["name"]+" · "+v["domain"])' "$existing"
            [[ -t 0 ]] || die "Повторная установка не нужна. Используйте upgrade-subscription-page --page-id $PAGE_ID или manage-subscription-page --page-id $PAGE_ID."
            info 'Открываем управление существующей страницей; новая копия и новый токен не создаются.'
            ACTION=manage-subscription-page; PAGE_OPERATION=list
            subscription_page_action
            return
        fi
    fi
    prepare_host; lock_operation
    choose_version
    confirm "Выполнить $ACTION ($VERSION)"
    release_source
    script="$HELPER_ROOT/subscription_pages.py"
    select_subscription_image
    step 'Готовый образ сайта подписки' prepare_subscription_image
    if [[ $ACTION == install-subscription-page && -z $PROJECT && -z $DIRECTORY ]]; then
        local owner
        owner=$(python3 -I "$script" reuse-port --root "$ROOT" --port "${PORT:-$SUBSCRIPTION_PORT}") || return $?
        if [[ $owner != null ]]; then
            PAGE_ID=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["id"])' "$owner")
            if [[ -n $DOMAIN ]]; then
                local current_domain
                current_domain=$(python3 -c 'import json,sys;print(json.loads(sys.argv[1])["domain"])' "$owner")
                [[ $DOMAIN == "$current_domain" ]] || die 'На этом порту уже работает ваша страница. Сначала обновите её без --domain; смена адреса доступна в управлении страницей.'
            fi
            info "Порт ${PORT:-$SUBSCRIPTION_PORT} занят нашей страницей: обновляем её на месте. Пересоздаётся только контейнер страницы; токен, настройки и остальные сервисы сохраняются."
            ACTION=upgrade-subscription-page
        fi
    fi
    if [[ $ACTION == upgrade-subscription-page ]]; then
        if [[ -z $PAGE_ID ]]; then
            python3 -I "$script" list --root "$ROOT"
            PAGE_ID=$(ask_required 'ID страницы для обновления') || return $?
        fi
        python3 -I "$script" upgrade --root "$ROOT" --page-id "$PAGE_ID" --image "$SUBSCRIPTION_IMAGE" --version "$SUBSCRIPTION_IMAGE_VERSION" --release "$TAG"
        python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups --component subscription-page
        info "Страница подписки обновлена до $SUBSCRIPTION_IMAGE_VERSION; состояние запуска сохранено."
        if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
        return
    fi
    endpoint=$(subscription_panel_endpoint) || return $?
    DOMAIN=$(ask_confirmed_domain 'Домен страницы подписки' "$DOMAIN") || return $?
    PROJECT=${PROJECT:-remnacust-subscription-page}
    DEPLOY=${DIRECTORY:-$ROOT/subscription-page}
    if [[ -z $DIRECTORY && $PROJECT != remnacust-subscription-page ]]; then DEPLOY="$ROOT/subscription-pages/$PROJECT"; fi
    PORT=$(choose_subscription_port "${PORT:-$SUBSCRIPTION_PORT}") || return $?
    if ! $PROXY_SET; then
        PROXY=existing
        if [[ -t 0 ]] && ! $YES; then
            choice=$(ask_yes_no 'Установить отдельный Caddy для HTTPS? Только если порты 80/443 свободны') || return $?
            [[ $choice != yes ]] || PROXY=caddy
        fi
    fi
    if [[ $PROXY == caddy ]]; then port_free 80; port_free 443; docker pull caddy:2.11.9-alpine; fi
    token_file="$WORK/subscription-token.txt"
    subscription_page_token "$endpoint" "$token_file" || return $?
    chmod 600 "$token_file"
    PAGE_ID=$(python3 -I "$script" install --root "$ROOT" --directory "$DEPLOY" --project "$PROJECT" --panel-url "$endpoint" --token-file "$token_file" --port "$PORT" --image "$SUBSCRIPTION_IMAGE" --domain "$DOMAIN" --proxy "$PROXY")
    rm -f -- "$token_file"
    install_cli
    info "Страница установлена. ID: $PAGE_ID. Каталог: $DEPLOY"
    info "Версия страницы подписки: $SUBSCRIPTION_IMAGE_VERSION. Установка страницы не обновляет панель."
    [[ $PROXY != existing ]] || info "Направьте HTTPS домена $DOMAIN на 127.0.0.1:$PORT в вашем reverse proxy."
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}

subscription_wizard() {
    local normalized preset=false choice operation=subscription-urls
    [[ -z $SUBSCRIPTION_URLS && $SUBSCRIPTION_SET == false ]] || preset=true
    if ! python3 "$HELPER" --help | grep -q -- '--subscription-urls'; then
        if $preset || $SUBSCRIPTION_PAGE; then die 'Этот выпуск не поддерживает адреса сайта подписки. Выберите latest.'; fi
        return 0
    fi
    if [[ -t 0 ]] && ! $YES && ! $SUBSCRIPTION_PAGE_SET; then
        info 'Сайт подписки — отдельная страница для пользователей; нужен отдельный домен.'
        choice=$(ask_yes_no 'Установить сайт подписки?') || return $?
        [[ $choice != yes ]] || SUBSCRIPTION_PAGE=true
    fi
    if $SUBSCRIPTION_PAGE; then
        [[ -f ${HELPER%/*}/subscription.cjs ]] && python3 "$HELPER" --help | grep -q -- '--subscription-image' || die 'Для установки сайта подписки выберите latest.'
        operation=subscription-domains
    elif ! $preset; then
        SUBSCRIPTION_URLS="https://$DOMAIN/api/sub"
        info 'Сайт подписки не устанавливается; ссылки выдаёт панель. Позже: remnacust install-subscription-page.'
        return 0
    fi
    while true; do
        if [[ -t 0 ]] && ! $YES && ! $preset; then
            info 'Укажите один или два отдельных домена через запятую; первый — основной.'
            info "HTTPS сайта: тот же способ, что у панели ($PROXY / ${TLS_METHOD:-ваш proxy})."
            SUBSCRIPTION_URLS=$(ask_required 'Домены сайта подписки') || return $?
        fi
        if normalized=$(helper "$operation" --domain "$DOMAIN" --subscription-urls "$SUBSCRIPTION_URLS"); then
            if [[ -t 0 ]] && ! $YES; then
                choice=$(ask_yes_no "Использовать адреса сайта подписки: ${normalized//$'\n'/, }?" y) || return $?
                if [[ $choice != yes ]]; then preset=false; SUBSCRIPTION_URLS=''; continue; fi
            fi
            if $SUBSCRIPTION_PAGE; then
                SUBSCRIPTION_URLS="https://${normalized//$'\n'/,https://}"
            else SUBSCRIPTION_URLS=${normalized//$'\n'/,}; fi
            if $SUBSCRIPTION_PAGE; then info "Будет установлен сайт подписки: $SUBSCRIPTION_URLS"
            else info "Используем существующий сайт: $SUBSCRIPTION_URLS; новый контейнер сайта не создаётся."; fi
            return 0
        fi
        [[ -t 0 ]] && ! $YES && ! $preset || die 'Исправьте --subscription-urls: один или два адреса сайта подписки'
    done
}
panel_ipv6_candidate() {
    [[ $COMPONENT == panel ]] || return 0
    case "$ACTION" in install-panel|upgrade-panel|migrate-remnawave-panel) ;; *) return 0;; esac
    helper panel-ipv6 --source "$1" --state "$STATE" --key "$PANEL_IPV6_MODE"
}
fresh_files() {
    local -a subscription_options=()
    local -a capability_options=()
    if [[ $COMPONENT == panel ]] && $PANEL_NET_ADMIN; then capability_options=(--panel-net-admin); fi
    if [[ $COMPONENT == node ]] && ! $NODE_NET_ADMIN; then capability_options=(--node-no-net-admin); fi
    if [[ $COMPONENT == node ]]; then
        capability_options+=(--node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}" --node-inbound-port "${NODE_INBOUND_PORT:-8443}")
        if $NODE_SITE_LOOPBACK; then capability_options+=(--node-site-loopback); fi
        if $NODE_HTTP_REDIRECT; then capability_options+=(--node-http-redirect); fi
    fi
    [[ $COMPONENT != panel || -z $SUBSCRIPTION_URLS ]] || subscription_options=(--subscription-urls "$SUBSCRIPTION_URLS")
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
        subscription_options+=(--subscription-image "$SUBSCRIPTION_IMAGE" --subscription-port "$SUBSCRIPTION_PORT")
    fi
    DEPLOY=${DIRECTORY:-$ROOT/$COMPONENT}; PROJECT=${PROJECT:-remnacust-$COMPONENT}
    [[ $DEPLOY == /* && $DEPLOY != / && ! -L $DEPLOY ]] || die 'Укажите безопасный абсолютный каталог'
    if [[ -d $DEPLOY ]] && [[ -n $(find "$DEPLOY" -mindepth 1 -maxdepth 1 -print -quit) ]]; then die 'Каталог не пуст: выберите upgrade или migrate'; fi
    if [[ -e $ROOT/registry/$COMPONENT.json || -L $ROOT/registry/$COMPONENT.json ]]; then
        [[ -n $REINSTALL_RECORD && ! -L $ROOT/registry/$COMPONENT.json ]] && cmp -- "$REINSTALL_RECORD" "$ROOT/registry/$COMPONENT.json" >/dev/null || die 'Компонент уже зарегистрирован'
    fi
    if [[ $COMPONENT == panel ]]; then
        [[ -z $NODE_DOMAIN$PANEL_IP ]] || die '--node-domain и --panel-ip предназначены для install-node'
        [[ -n $DOMAIN ]] || DOMAIN=$(ask_confirmed_domain 'Домен панели') || return $?
        PORT=${PORT:-3000}
    else
        PORT=${PORT:-2222}
        if [[ -z ${REMNACUST_NODE_SECRET:-} ]]; then
            ask_node_secret || return 1
        fi
        export REMNACUST_NODE_SECRET
    fi
    local -a validation=(--domain "$DOMAIN" --node-domain "$NODE_DOMAIN" --port "$PORT" --project "$PROJECT")
    [[ -z $PANEL_IP ]] || validation+=(--key "$PANEL_IP")
    helper validate "${validation[@]}"
    local project_containers
    project_containers=$(docker ps --all --quiet --filter "label=com.docker.compose.project=$PROJECT") || die 'Не удалось повторно проверить проект Compose: Docker недоступен'
    [[ -z $project_containers ]] || die 'Проект Compose уже существует; используйте upgrade или migrate'
    if project_has_volumes "$PROJECT"; then die 'Тома выбранного проекта уже существуют; для новой установки выберите другое --project-name'; fi
    port_free "$PORT"
    if [[ $COMPONENT == panel && $PROXY == caddy ]]; then port_free 80; port_free 443; fi
    if [[ $COMPONENT == node ]]; then step 'Проверка ключа ноды' validate_node_key; fi
    mkdir -p "$DEPLOY"; chmod 700 "$DEPLOY"
    if [[ $COMPONENT == panel ]]; then
        [[ -f $WORK/backup-password.txt && ! -L $WORK/backup-password.txt ]] || backup_password_wizard
        cp -- "$WORK/backup-password.txt" "$DEPLOY/backup-password.txt"; chmod 600 "$DEPLOY/backup-password.txt"
        helper panel-env --source "$SOURCE/panel/backend/.env.sample" --target "$DEPLOY/.env" --domain "$DOMAIN" --port "$PORT" "${subscription_options[@]}"
        if $SUBSCRIPTION_PAGE; then
            : > "$DEPLOY/subscription.env"; chmod 600 "$DEPLOY/subscription.env"
            tls_helper caddy --domain "$DOMAIN" --email "$EMAIL" --method "${TLS_METHOD:-auto}" --directory "$DEPLOY" --subscription-urls "$SUBSCRIPTION_URLS"
        elif [[ ${TLS_METHOD:-auto} == auto ]]; then
            { [[ -z $EMAIL ]] || printf '{\n    email %s\n}\n\n' "$EMAIL"; printf '%s {\n    reverse_proxy remnawave:3000\n}\n' "$DOMAIN"; } > "$DEPLOY/Caddyfile"
        else tls_helper caddy --domain "$DOMAIN" --email "$EMAIL" --method "$TLS_METHOD" --directory "$DEPLOY"; fi
    else
        helper node-env --target "$DEPLOY/.env" --port "$PORT"
        mkdir -p "$DEPLOY/run" "$DEPLOY/logs"
        install -d -m 0700 "$DEPLOY/state/host-policy" "$DEPLOY/state/core-manager"
    fi
    STATE="$WORK/state.json"
    helper fresh --component "$COMPONENT" --directory "$DEPLOY" --project "$PROJECT" --image "$IMAGE" --domain "$DOMAIN" \
        --port "$PORT" --proxy "$PROXY" --node-domain "$NODE_DOMAIN" "${subscription_options[@]}" "${capability_options[@]}" --target "$DEPLOY/docker-compose.yml" --state "$STATE"
    panel_ipv6_candidate "$DEPLOY/docker-compose.yml"
    if [[ $COMPONENT == panel && $PROXY == caddy && ${TLS_METHOD:-auto} != auto ]]; then
        python3 - "$DEPLOY/docker-compose.yml" "$DEPLOY" <<'PY'
import json,sys
p=sys.argv[1];s=json.load(open(p));s['services']['caddy']['volumes'].append(sys.argv[2]+'/certs:/var/lib/remnacust/tls:ro')
json.dump(s,open(p,'w'),indent=2)
PY
    fi
    load_state; START_APPS=("${APPS[@]}" "${EXTRAS[@]}")
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then START_APPS=(remnawave "${EXTRAS[@]}"); fi
}

managed_subscription_options() {
    local urls=''
    if [[ -n $STATE && -f $STATE ]]; then
        urls=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(",".join(s.get("subscriptionUrls",[])) if s.get("subscriptionPage") else "")' "$STATE")
    elif $SUBSCRIPTION_PAGE; then urls=$SUBSCRIPTION_URLS; fi
    [[ -z $urls ]] || printf '%s' "$urls"
}
initialize_subscription_page() {
    local urls script id token_uuid
    urls=$(managed_subscription_options); [[ -n $urls ]] || return 0
    [[ ! -L $DEPLOY/subscription.env ]] || die 'subscription.env не должен быть символической ссылкой'
    if [[ ! -s $DEPLOY/subscription.env ]]; then
        script="${HELPER%/*}/subscription.cjs"
        [[ -f $script ]] || die 'Не найден помощник настройки сайта подписки'
        id=$(compose ps --quiet "$(get mainService)"); token_uuid=$(get subscriptionTokenUuid)
        # stdout contains the credential: keep it out of the operation log.
        docker exec -i --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" "$id" node - < "$script" > "$WORK/subscription-token.txt"
        chmod 600 "$WORK/subscription-token.txt"
        helper subscription-env --source "$WORK/subscription-token.txt" --target "$DEPLOY/subscription.env"
        rm -f -- "$WORK/subscription-token.txt"
    fi
    chmod 600 "$DEPLOY/subscription.env"
    compose up -d --no-build --pull never remnawave-subscription-page
    local -a START_APPS=(remnawave-subscription-page)
    wait_ready
}
tls_helper() {
    local script="${HELPER%/*}/tls.py"
    [[ -f $script ]] || die 'В выбранном выпуске нет настройки TLS. Используйте latest.'
    python3 "$script" "$@"
}
node_site_wizard() {
    [[ -n $NODE_DOMAIN ]] || return 0
    local public_choice default_public=n default_selfsteal=y
    local stored_mode='' stored_loopback='' stored_redirect='' requested_site_port=$NODE_SITE_PORT default_mode=selfsteal
    NODE_SITE_LOOPBACK=false NODE_SITE_LOOPBACK_CHOICE='' NODE_HTTP_REDIRECT=false
    if [[ -n $STATE && -f $STATE ]]; then
        stored_mode=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSiteMode","selfsteal") if s.get("nodeDomain") else "")' "$STATE") || return $?
        stored_loopback=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("nodeSelfstealPort",""))' "$STATE") || return $?
        stored_redirect=$(get nodeHttpRedirect 2>/dev/null) || stored_redirect=''
        [[ -n $NODE_SITE_PORT ]] || NODE_SITE_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSitePort",443))' "$STATE") || return $?
        [[ -n $NODE_INBOUND_PORT ]] || NODE_INBOUND_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeInboundPort",8443))' "$STATE") || return $?
    fi
    if [[ -n $requested_site_port ]]; then
        default_mode=standalone
    elif [[ -n $stored_mode ]]; then
        default_mode=$stored_mode
    elif [[ -z $NODE_SITE_MODE ]] &&
         ((10#${NODE_SITE_PORT:-443} != 10#${PORT:-2222} && 10#${NODE_SITE_PORT:-443} != 10#${NODE_INBOUND_PORT:-8443})) &&
         port_free "$((10#${NODE_SITE_PORT:-443}))" >/dev/null 2>&1; then
        default_mode=standalone
    fi
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        [[ $default_mode != standalone ]] || default_public=y
        if [[ $stored_loopback != 9443 ]] &&
           { [[ $stored_mode == standalone ]] || ! port_free 9443 >/dev/null 2>&1; }; then
            default_selfsteal=n
        fi
        public_choice=$(ask_yes_no 'Установить публичный HTTPS-сайт?' "$default_public") || return $?
        NODE_SITE_LOOPBACK_CHOICE=$(ask_yes_no 'Установить локальный Selfsteal (127.0.0.1:9443)?' "$default_selfsteal") || return $?
        if [[ $public_choice == yes ]]; then
            NODE_SITE_MODE=standalone
        elif [[ $NODE_SITE_LOOPBACK_CHOICE == yes ]]; then
            NODE_SITE_MODE=selfsteal
        else
            NODE_DOMAIN='' NODE_DOMAIN_CONFIRMED='' NODE_SITE_PORT='' NODE_INBOUND_PORT='' TLS_METHOD=''
            return 0
        fi
    fi
    NODE_SITE_MODE=${NODE_SITE_MODE:-$default_mode}
    [[ $NODE_SITE_MODE == selfsteal || $NODE_SITE_MODE == standalone ]] || die 'Режим сайта: selfsteal или standalone'
    if [[ $NODE_SITE_MODE == standalone ]]; then
        helper validate --port "${PORT:-2222}" >/dev/null || return $?
        if [[ -t 0 ]] && ! $YES; then
            while true; do
                NODE_SITE_PORT=$(ask 'Порт HTTPS-сайта' "${NODE_SITE_PORT:-443}") || return $?
                NODE_INBOUND_PORT=$(ask 'Порт входа Xray в профиле панели' "${NODE_INBOUND_PORT:-8443}") || return $?
                if helper validate --port "$NODE_SITE_PORT" >/dev/null && helper validate --port "$NODE_INBOUND_PORT" >/dev/null &&
                   [[ $((10#$NODE_SITE_PORT)) != $((10#${PORT:-2222})) && $((10#$NODE_INBOUND_PORT)) != $((10#${PORT:-2222})) && $((10#$NODE_SITE_PORT)) != $((10#$NODE_INBOUND_PORT)) ]]; then break; fi
                printf '  Порты API, сайта и входа Xray должны быть разными числами от 1 до 65535.\n' >&2
            done
        fi
        NODE_SITE_PORT=${NODE_SITE_PORT:-443}; NODE_INBOUND_PORT=${NODE_INBOUND_PORT:-8443}
        helper validate --port "$NODE_SITE_PORT" >/dev/null || return $?
        helper validate --port "$NODE_INBOUND_PORT" >/dev/null || return $?
        NODE_SITE_PORT=$((10#$NODE_SITE_PORT)); NODE_INBOUND_PORT=$((10#$NODE_INBOUND_PORT))
        [[ $NODE_SITE_PORT != "$((10#${PORT:-2222}))" && $NODE_INBOUND_PORT != "$((10#${PORT:-2222}))" && $NODE_SITE_PORT != "$NODE_INBOUND_PORT" ]] || die 'Порты API, сайта и входа Xray должны отличаться'
        if [[ $NODE_SITE_LOOPBACK_CHOICE != no ]]; then
            if ((10#${PORT:-2222} != 9443 && NODE_SITE_PORT != 9443 && NODE_INBOUND_PORT != 9443)) &&
               { [[ $stored_loopback == 9443 ]] || port_free 9443 >/dev/null 2>&1; }; then
                NODE_SITE_LOOPBACK=true
            elif [[ $NODE_SITE_LOOPBACK_CHOICE == yes ]]; then
                die 'Для Selfsteal нужен свободный TCP 9443. Выберите другие порты API, HTTPS-сайта и входа Xray.'
            fi
        fi
        if ((10#${PORT:-2222} != 80 && NODE_SITE_PORT != 80 && NODE_INBOUND_PORT != 80)) &&
           { [[ $stored_redirect == True ]] || port_free 80 >/dev/null 2>&1; }; then
            NODE_HTTP_REDIRECT=true
        else
            info 'TCP 80 занят или зарезервирован. Открывайте сайт по HTTPS.'
        fi
    else
        ((10#${NODE_INBOUND_PORT:-8443} != 9443)) || die 'Порт 9443 нужен локальному сайту Selfsteal. Выберите другой порт входа Xray.'
        info 'Публичный HTTPS в режиме Selfsteal начинает отвечать после настройки входа Xray в панели.'
    fi
}
certificate_wizard() {
    local choice domain suggested
    if [[ $COMPONENT == panel ]]; then
        [[ -n $DOMAIN ]] || DOMAIN=$(ask_confirmed_domain 'Домен панели') || return $?
        if [[ -t 0 ]] && ! $YES && ! $PROXY_SET; then
            printf '\n  HTTPS панели\n  1  Caddy в Docker (новая установка)\n  2  Свой существующий Nginx/Caddy\n'
            choice=$(ask 'Reverse proxy' 1)
            case "$choice" in 1) PROXY=caddy;;2) PROXY=existing;;*) die 'Выберите 1 или 2';;esac
        fi
        if [[ $PROXY == existing ]]; then
            [[ -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL ]] || die 'При --proxy existing сертификат настраивается в вашем proxy; параметры TLS здесь не нужны'
            info 'Ваш proxy и сертификаты сохраняются. Backend будет доступен на 127.0.0.1.'
            return 0
        fi
        domain=$DOMAIN; suggested=auto
    else
        if [[ -t 0 ]] && ! $YES; then
            [[ -n $PORT ]] || PORT=$(ask 'Порт API ноды' 2222)
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR панели, с которого разрешён ping (Enter — без ограничения)')
        fi
        if [[ -t 0 && -z $NODE_DOMAIN ]] && ! $YES; then
            choice=$(ask_yes_no 'Настроить TLS/XHTTP на ноде?')
            case "$choice" in
                yes) NODE_DOMAIN=$(ask_confirmed_domain 'Домен ноды') || return $?; NODE_DOMAIN_CONFIRMED=$NODE_DOMAIN;;
                no) ;;
            esac
        fi
        if [[ -z $NODE_DOMAIN ]]; then
            [[ -z $TLS_METHOD$CERT_FILE$KEY_FILE$DNS_CREDENTIALS$EMAIL$NODE_SITE_PORT$NODE_INBOUND_PORT && $NODE_SITE_MODE != standalone ]] || die 'Для TLS и сайта ноды укажите --node-domain'
            return 0
        fi
        node_site_wizard || return $?
        [[ -n $NODE_DOMAIN ]] || return 0
        domain=$NODE_DOMAIN; suggested=http
    fi
    if [[ -z $TLS_METHOD ]]; then
        if [[ -t 0 ]] && ! $YES; then
            printf '\n  Сертификат для %s\n  1  Автоматически · %s\n  2  Cloudflare DNS · API token\n  3  Gcore DNS · API token\n  4  Уже есть сертификат и приватный ключ\n' "$domain" "$suggested"
            case "$(ask 'Способ получения сертификата' 1)" in
                1) TLS_METHOD=$suggested;;2) TLS_METHOD=cloudflare;;3) TLS_METHOD=gcore;;4) TLS_METHOD=existing;;*) die 'Выберите 1–4';;
            esac
        else TLS_METHOD=$suggested; fi
    fi
    [[ $COMPONENT != node || $TLS_METHOD != auto ]] || die 'auto используется только Caddy панели; для ноды выберите http, DNS или existing'
    if [[ $COMPONENT == panel && $TLS_METHOD == http ]]; then TLS_METHOD=auto; fi
    if [[ $TLS_METHOD == existing ]]; then
        [[ -n $CERT_FILE ]] || CERT_FILE=$(ask 'Путь к fullchain.pem' "/etc/letsencrypt/live/$domain/fullchain.pem")
        [[ -n $KEY_FILE ]] || KEY_FILE=$(ask 'Путь к privkey.pem' "/etc/letsencrypt/live/$domain/privkey.pem")
        [[ -z $EMAIL$DNS_CREDENTIALS ]] || die 'Для готового сертификата email и DNS credentials не нужны'
    else
        [[ -z $CERT_FILE$KEY_FILE ]] || die 'Пути к сертификату доступны при --tls-method existing'
        if [[ -z $EMAIL ]]; then
            while true; do
                EMAIL=$(ask_required "Email для Let's Encrypt") || return $?
                [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] && break
                printf '  ! некорректный email, повторите ввод\n' >&2
            done
        else
            [[ $EMAIL =~ ^[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$ ]] || die 'Некорректный email'
        fi
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            if [[ -z $DNS_CREDENTIALS ]]; then
                [[ -t 0 ]] || die 'Укажите --dns-credentials (INI, права 600)'
                local secret
                while true; do
                    IFS= read -r -s -p "API token $TLS_METHOD (ввод скрыт): " secret || return 1
                    printf '\n'
                    secret=$(trim_answer "$secret")
                    [[ $secret =~ ^[A-Za-z0-9_.=-]+$ ]] && break
                    printf '  ! введите API token без пробелов\n' >&2
                done
                DNS_CREDENTIALS="$WORK/dns.ini"
                if [[ $TLS_METHOD == cloudflare ]]; then printf 'dns_cloudflare_api_token = %s\n' "$secret" > "$DNS_CREDENTIALS"
                else printf 'dns_gcore_apitoken = %s\n' "$secret" > "$DNS_CREDENTIALS"; fi
                unset secret
            fi
        else
            [[ -z $DNS_CREDENTIALS ]] || die 'DNS credentials нужны только для Cloudflare/Gcore'
            info "A/AAAA $domain должны указывать на сервер; для HTTP-01 нужен доступ к TCP 80."
        fi
    fi
}
certificate_preflight() {
    if [[ $COMPONENT == node && $TLS_METHOD == http && ( $((10#${NODE_SITE_PORT:-443})) == 80 || $((10#${NODE_INBOUND_PORT:-8443})) == 80 ) ]]; then
        die 'HTTP-01 использует TCP 80. Выберите другой порт сайта/входа Xray или DNS-сертификат.'
    fi
    if [[ $COMPONENT == node && ${NODE_SITE_MODE:-selfsteal} == standalone ]]; then
        local current_site=''
        if [[ -n $STATE && -f $STATE ]]; then current_site=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE"); fi
        [[ $current_site == "$NODE_SITE_PORT" ]] || port_free "$NODE_SITE_PORT" || return $?
    fi
    if [[ $COMPONENT == node && $TLS_METHOD == http ]]; then
        if $NODE_HTTP_REDIRECT; then
            info 'После установки TCP 80 будет обслуживать HTTP-редирект и проверку Let’s Encrypt.'
        elif [[ -n $PANEL_IP ]]; then
            info 'Для HTTP-01 TCP 80 временно открывается во время выпуска и продления сертификата; затем снова закрывается.'
        fi
    fi
    local domain=${NODE_DOMAIN:-$DOMAIN}
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    if [[ $COMPONENT == panel && ( $PORT == 80 || $PORT == 443 ) ]]; then die 'Порты 80/443 нужны Caddy. Выберите другой --port для backend панели (по умолчанию 3000).'; fi
    if [[ $COMPONENT == node && $TLS_METHOD == http && $PORT == 80 ]]; then die 'HTTP-01 и его продление используют порт 80. Выберите другой API-порт ноды или DNS/готовый сертификат.'; fi
    [[ -n $TLS_METHOD ]] || return 0
    if [[ $TLS_METHOD == existing ]]; then
        tls_helper validate --domain "$domain" --certificate "$CERT_FILE" --key "$KEY_FILE" "${subscription_options[@]}"
    elif [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
        tls_helper credentials --method "$TLS_METHOD" --source "$DNS_CREDENTIALS" --target "$WORK/dns-validated.ini"
    elif [[ $TLS_METHOD == http ]]; then
        if [[ $COMPONENT != node || ! -f $STATE || $(get nodeHttpRedirect 2>/dev/null) != True ]]; then port_free 80; fi
    fi
}
dns_addresses() {
    # Query public DNS rather than /etc/hosts; bound even hostname resolution time.
    timeout 25 python3 - "$1" <<'PY'
import ipaddress,json,re,sys,urllib.request
host=sys.argv[1]
if not re.fullmatch(r'(?=.{1,253}\Z)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}',host):
    raise SystemExit('Некорректный домен; укажите имя без https://, порта и пути')
class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):return None
opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),NoRedirect())
addresses=None
for endpoint in ['https://dns.google/resolve','https://cloudflare-dns.com/dns-query']:
    try:
        found=set()
        for kind in [1,28]:
            request=urllib.request.Request(endpoint+'?name='+host+'&type='+str(kind),headers={'Accept':'application/dns-json'})
            with opener.open(request,timeout=5) as response:body=response.read(131073)
            if len(body)>131072:raise ValueError()
            data=json.loads(body)
            if not isinstance(data,dict) or type(data.get('Status')) is not int or data['Status'] not in [0,3] or data.get('TC') is not False:raise ValueError()
            for row in data.get('Answer',[]):
                if row.get('type')==kind:
                    address=ipaddress.ip_address(row['data'])
                    if address.version!=(4 if kind==1 else 6):raise ValueError()
                    found.add(str(address))
        addresses=found;break
    except (OSError,ValueError,KeyError,TypeError,AttributeError):continue
if addresses is None:raise SystemExit('Публичный DNS недоступен или ответ A/AAAA неполный: '+host)
if not addresses:raise SystemExit('У домена нет A/AAAA: '+host)
print('\n'.join(sorted(addresses)))
PY
}
server_addresses() {
    local addresses='' external family endpoint
    if [[ -n $SERVER_IPS ]]; then
        addresses=${SERVER_IPS//,/$'\n'}
    else
        # Public interfaces cover multihomed servers; HTTPS discovery also covers NAT.
        addresses=$(python3 - <<'PY'
import ipaddress,json,subprocess
try:
    rows = json.loads(subprocess.run(
        ['ip', '-j', 'address', 'show', 'scope', 'global'],
        capture_output=True, text=True, check=True, timeout=5,
    ).stdout)
except (OSError, ValueError, subprocess.SubprocessError):
    rows = []
for row in rows:
    for info in row.get('addr_info', []):
        local = info.get('local')
        if not isinstance(local, str):
            continue
        try:
            address = ipaddress.ip_address(local)
        except ValueError:
            continue
        if address.is_global:
            print(address)
PY
        )
        for family in 4 6; do
            endpoint=https://api.ipify.org
            [[ $family != 6 ]] || endpoint=https://api6.ipify.org
            if external=$(curl "-$family" --fail --silent --show-error --noproxy '*' --connect-timeout 3 --max-time 5 --max-filesize 128 --proto '=https' "$endpoint" 2>/dev/null); then
                addresses+=$'\n'"$external"
            fi
        done
    fi
    python3 - "$addresses" <<'PY'
import ipaddress,sys
try:
    addresses={ipaddress.ip_address(value.strip()) for value in sys.argv[1].splitlines() if value.strip()}
    if not addresses or any(not a.is_global for a in addresses):raise ValueError()
except ValueError:raise SystemExit('Не удалось определить публичные IP сервера. Укажите --server-ip IPv4[,IPv6].')
print('\n'.join(sorted(map(str,addresses))))
PY
}
check_dns() {
    local domain=$1 actual expected address mismatch=false
    if ! actual=$(dns_addresses "$domain"); then
        printf '  DNS %s не подтверждён. Проверьте записи A/AAAA и доступность DNS; повторите действие.\n' "$domain" >&2
        return 1
    fi
    expected=$(server_addresses) || return $?
    while IFS= read -r address; do
        if ! grep -Fxq -- "$address" <<< "$expected"; then mismatch=true; fi
    done <<< "$actual"
    if $mismatch; then
        info "DNS $domain: ${actual//$'\n'/, }"
        info "IP сервера: ${expected//$'\n'/, }"
        printf '  A/AAAA %s ведут на другой IP. Исправьте записи, включая IPv6, и дождитесь обновления DNS.\n  Для сервера за NAT укажите --server-ip IPv4[,IPv6].\n' "$domain" >&2
        return 1
    fi
    info "✓ A/AAAA $domain указывают на сервер"
}
dns_preflight() {
    # DNS-01 and an external proxy may legitimately use a different frontend IP.
    [[ $TLS_METHOD == auto || $TLS_METHOD == http ]] || return 0
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    check_dns "${NODE_DOMAIN:-$DOMAIN}" || die 'DNS не соответствует серверу. Контейнеры установки не созданы; исправьте домен и повторите действие.'
    if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
        local host; local -a hosts=()
        local validated_hosts
        validated_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$SUBSCRIPTION_URLS") || return 1
        mapfile -t hosts <<< "$validated_hosts"
        for host in "${hosts[@]}"; do check_dns "$host" || die 'DNS сайта подписки не соответствует серверу. Исправьте записи и повторите установку.'; done
    fi
}
valid_panel_response() {
    python3 - "$1" <<'PY'
import json,sys
try:
    data=json.load(open(sys.argv[1]));response=data.get('response') if isinstance(data,dict) else None
    if not isinstance(response,dict) or any(type(response.get(k)) is not bool for k in ['isLoginAllowed','isRegisterAllowed']):raise ValueError()
except (OSError,ValueError,TypeError):raise SystemExit('Адрес отвечает, но /api/auth/status не вернул ответ панели. Проверьте домен и reverse proxy.')
PY
}
wait_panel_https() {
    local deadline=$((SECONDS+HTTPS_TIMEOUT)) remaining limit
    while ((SECONDS<deadline)); do
        remaining=$((deadline-SECONDS)); limit=8
        ((remaining>=limit)) || limit=$remaining
        if curl --fail --silent --show-error --noproxy '*' --connect-timeout 3 --max-time "$limit" --max-filesize 1048576 --proto '=https' \
            "https://$DOMAIN/api/auth/status" -o "$WORK/https-status.json" 2> "$WORK/https-error.txt"; then
            if valid_panel_response "$WORK/https-status.json" 2> "$WORK/https-error.txt"; then return 0; fi
        fi
        ((SECONDS<deadline)) || break
        sleep 2
    done
    cat "$WORK/https-error.txt" >&2
    return 1
}
wait_subscription_https() {
    local urls host code deadline remaining limit
    local -a hosts=()
    urls=$(managed_subscription_options); [[ -n $urls ]] || return 0
    local validated_hosts
    validated_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$urls") || return 1
    mapfile -t hosts <<< "$validated_hosts"
    for host in "${hosts[@]}"; do
        deadline=$((SECONDS+HTTPS_TIMEOUT))
        while ((SECONDS<deadline)); do
            remaining=$((deadline-SECONDS)); limit=8; ((remaining>=limit)) || limit=$remaining
            code=$(curl --silent --show-error --noproxy '*' --connect-timeout 3 --max-time "$limit" --max-filesize 1048576 --proto '=https' \
                "https://$host/" -o /dev/null -w '%{http_code}' 2> "$WORK/subscription-https-error.txt") || code=''
            # The page needs a user's short UUID; the bare domain normally returns 404.
            [[ $code != 200 && $code != 404 ]] || break
            sleep 2
        done
        if [[ $code != 200 && $code != 404 ]]; then
            printf '  HTTPS сайта %s не подтверждён; проверьте DNS и Caddy.\n' "$host" >&2
            return 1
        fi
    done
}
https_diagnostics() {
    printf '  HTTPS %s не подтверждён. Проверьте A/AAAA, доступ к TCP 80/443 и firewall сервера/провайдера.\n' "$DOMAIN" >&2
    if [[ -f $WORK/https-error.txt ]]; then head -c 600 "$WORK/https-error.txt" >&2; printf '\n' >&2; fi
    if [[ " ${EXTRAS[*]} " == *' caddy '* ]]; then compose logs --tail 30 --no-color caddy >> "$LOG" 2>&1 || true; fi
    printf '  Запущенная панель и данные сохранены. После исправления: sudo bash installer.sh check-panel\n  Журнал, включая Caddy: %s\n' "$LOG" >&2
}
obtain_certificate() {
    local domain=${NODE_DOMAIN:-$DOMAIN} lineage
    local -a domains=(--domain "$domain") hosts=(); local subscriptions host
    subscriptions=$(managed_subscription_options)
    if [[ -n $subscriptions ]]; then
        local validated_hosts
        validated_hosts=$(helper subscription-domains --domain "$domain" --subscription-urls "$subscriptions") || return 1
        mapfile -t hosts <<< "$validated_hosts"
        for host in "${hosts[@]}"; do domains+=(--domain "$host"); done
    fi
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    [[ -n $TLS_METHOD && $TLS_METHOD != auto && $TLS_METHOD != existing ]] || return 0
        ACME_ROOT="$ROOT/acme/${PROJECT:-remnacust-$COMPONENT}"
        install -d -m 0700 "$ACME_ROOT"
        CERTBOT="$ROOT/tools/certbot/bin/certbot"
        if [[ ! -x $CERTBOT ]] || ! "$CERTBOT" plugins --authenticators --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs" 2>/dev/null | grep -q dns-gcore; then
            package_step 'Пакеты для ACME' update -o APT::Update::Error-Mode=any || return $?
            package_step 'Python venv и OpenSSL' install python3-venv openssl || return $?
            [[ -x $ROOT/tools/certbot/bin/python ]] || step 'Среда Certbot' python3 -m venv "$ROOT/tools/certbot"
            step 'Certbot и DNS-плагины' "$ROOT/tools/certbot/bin/pip" install --disable-pip-version-check --only-binary=:all: certbot==5.8.0 certbot-dns-cloudflare==5.8.0 certbot-dns-gcore==0.1.8
        fi
        local -a auth=(--standalone)
        if [[ $TLS_METHOD == cloudflare || $TLS_METHOD == gcore ]]; then
            tls_helper credentials --method "$TLS_METHOD" --source "$DNS_CREDENTIALS" --target "$ACME_ROOT/dns.ini"
            auth=(--authenticator "dns-$TLS_METHOD" "--dns-$TLS_METHOD-credentials" "$ACME_ROOT/dns.ini" "--dns-$TLS_METHOD-propagation-seconds" 90)
        else port_free 80; fi
        local acme_open=false cert_status=0
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP ]] && command -v nft >/dev/null; then
            python3 -I "$HELPER_ROOT/node_firewall.py" acme-open
            acme_open=true
        fi
        step 'Сертификат Let’s Encrypt' acme_certbot "$CERTBOT" certonly --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs"             --non-interactive --agree-tos --email "$EMAIL" --cert-name "$domain" "${domains[@]}" "${auth[@]}" || cert_status=$?
        if $acme_open; then python3 -I "$HELPER_ROOT/node_firewall.py" acme-close || cert_status=1; fi
        if ((cert_status != 0)); then
            info "Подробности ACME: $ACME_ROOT/logs/letsencrypt.log"
            return "$cert_status"
        fi
        lineage="$ACME_ROOT/config/live/$domain"
        CERT_FILE="$lineage/fullchain.pem"; KEY_FILE="$lineage/privkey.pem"
}
acme_certbot() {
    if [[ $TLS_METHOD == http && ( $COMPONENT != node || -n $PANEL_IP ) ]]; then
        python3 -I "$HELPER_ROOT/ufw_guard.py" --root "$ROOT" -- "$@"
    else "$@"; fi
}
configure_certificate() {
    local domain=${NODE_DOMAIN:-$DOMAIN} hook service renew_cli
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    [[ $COMPONENT != panel || $PROXY == caddy ]] || return 0
    [[ -n $TLS_METHOD && $TLS_METHOD != auto ]] || return 0
    tls_helper copy --domain "$domain" --certificate "$CERT_FILE" --key "$KEY_FILE" --directory "$DEPLOY" "${subscription_options[@]}"
    tls_helper record --state "$STATE" --method "$TLS_METHOD" --certificate "$CERT_FILE" --key "$KEY_FILE"
    helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
    if [[ $COMPONENT == node ]]; then
        local -a site_options=()
        if $NODE_SITE_LOOPBACK; then site_options+=(--node-site-loopback); fi
        if $NODE_HTTP_REDIRECT; then site_options+=(--node-http-redirect); fi
        helper node-proxy --directory "$DEPLOY" --domain "$domain" --node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}" "${site_options[@]}"
        step 'Проверка Nginx' compose run --rm --no-deps --entrypoint nginx node-nginx -t
    else step 'Проверка Caddy' compose run --rm --no-deps --entrypoint caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile; fi
    schedule_certificate_renewal
}
schedule_certificate_renewal() {
    local domain=${NODE_DOMAIN:-$DOMAIN} hook service renew_cli
    [[ $TLS_METHOD != auto ]] || return 0
    ACME_ROOT=${ACME_ROOT:-$ROOT/acme/$PROJECT}
    CERTBOT=${CERTBOT:-$ROOT/tools/certbot/bin/certbot}
    install -d -m 0700 "$ACME_ROOT"
    if [[ $TLS_METHOD != existing ]]; then
        hook="$ACME_ROOT/deploy-hook.sh"; renew_cli="$ACME_ROOT/renew.sh"
        printf '#!/usr/bin/env bash\nset -eu\nexport REMNACUST_ROOT=%q\nexec /usr/local/bin/remnacust renew-%s-certificate --yes\n' "$ROOT" "$COMPONENT" > "$hook"
        local -a renewal_hooks=() renewal_auth=()
        if [[ $COMPONENT == node && $TLS_METHOD == http && -f $STATE && $(get nodeHttpRedirect 2>/dev/null) == True ]]; then
            renewal_auth=(--cert-name "$domain" --webroot --webroot-path "$DEPLOY/acme-webroot")
        elif [[ $COMPONENT == node && $TLS_METHOD == http ]]; then
            renewal_auth=(--cert-name "$domain" --standalone)
        fi
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP && " ${renewal_auth[*]} " != *' --webroot '* ]]; then
            printf '#!/usr/bin/env bash\nset -eu\nexec /usr/bin/python3 -I /etc/remnacust-node-firewall/guard.py acme-open\n' > "$ACME_ROOT/acme-open.sh"
            printf '#!/usr/bin/env bash\nset -eu\nexec /usr/bin/python3 -I /etc/remnacust-node-firewall/guard.py acme-close\n' > "$ACME_ROOT/acme-close.sh"
            chmod 0700 "$ACME_ROOT/acme-open.sh" "$ACME_ROOT/acme-close.sh"
            renewal_hooks=(--pre-hook "$ACME_ROOT/acme-open.sh" --post-hook "$ACME_ROOT/acme-close.sh")
        fi
        local -a renewal_command=("$CERTBOT")
        if [[ $COMPONENT != node || -n $PANEL_IP ]]; then
            install -m 0700 "${HELPER%/*}/ufw_guard.py" "$ACME_ROOT/ufw_guard.py"
            renewal_command=(/usr/bin/python3 -I "$ACME_ROOT/ufw_guard.py" --root "$ROOT" -- "$CERTBOT")
        fi
        { printf '#!/usr/bin/env bash\nset -eu\nexec '; printf '%q ' "${renewal_command[@]}"; printf 'renew --quiet --config-dir %q --work-dir %q --logs-dir %q --deploy-hook %q' "$ACME_ROOT/config" "$ACME_ROOT/work" "$ACME_ROOT/logs" "$hook"; if ((${#renewal_auth[@]})); then printf ' %q' "${renewal_auth[@]}"; fi; if ((${#renewal_hooks[@]})); then printf ' %q' "${renewal_hooks[@]}"; fi; printf '\n'; } > "$renew_cli"
        chmod 0700 "$hook" "$renew_cli"
        service="remnacust-acme-$PROJECT"
        tls_helper timer --service "$service" --script "$renew_cli"
        systemctl daemon-reload
        systemctl enable --now "$service.timer"
    else info "Готовый сертификат подключён. После продления выполните remnacust renew-$COMPONENT-certificate."; fi
}
panel_continuity_preflight() {
    [[ $ACTION == upgrade-panel && $COMPONENT == panel ]] || return 0
    if $ALLOW_DISRUPTION; then
        info 'ВНИМАНИЕ: --allow-disruption: работа нод во время обновления панели не гарантируется.'
        return 0
    fi
    local id count
    # Discovery captured the current container before any Compose changes.
    if ! id=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[0]["Id"])' "$WORK/container.before.json" 2>/dev/null) ||
       [[ ! $id =~ ^[a-f0-9]{12,64}$ ]]; then
        info 'ВНИМАНИЕ: проверить автономность нод не удалось. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
        return 0
    fi
    # Inspect the entry without executing it: an old CLI may open an interactive menu.
    if ! timeout --kill-after=5s 10s docker exec "$id" node -e '
try {
    const fs = require("node:fs"), file = "/opt/app/dist/cli.js";
    const stat = fs.statSync(file);
    if (!stat.isFile() || stat.size > 16 * 1024 * 1024 ||
        !fs.readFileSync(file, "utf8").includes("check-node-continuity")) process.exit(1);
} catch { process.exit(1); }
' >/dev/null 2>&1; then
        # Use the already verified candidate image to check older panels without
        # executing their interactive CLI or stopping their applications.
        if ! count=$(python3 -I "$HELPER_ROOT/panel_continuity.py" --inspect "$WORK/container.before.json" --image "$IMAGE" 2>/dev/null) ||
           [[ ! $count =~ ^[0-9]{1,5}$ ]]; then
            info 'ВНИМАНИЕ: автономность нод не подтверждена. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
            return 0
        fi
        info "Непрерывность работы нод подтверждена: $count."
        return 0
    fi
    # Bound both runtime and output inside the container. Only a validated count
    # crosses into installer output; CLI diagnostics may contain private details.
    if ! count=$(timeout --kill-after=5s 130s docker exec "$id" node -e '
try {
    const result = require("node:child_process").spawnSync(process.execPath,
        ["/opt/app/dist/cli.js", "check-node-continuity"],
        { timeout: 120000, maxBuffer: 16384, killSignal: "SIGKILL", stdio: ["ignore", "pipe", "ignore"] });
    if (result.error || result.signal || result.status !== 0) process.exit(1);
    const value = JSON.parse(result.stdout.toString("utf8"));
    if (value?.ready !== true || !Number.isSafeInteger(value.nodeCount) || value.nodeCount < 0) process.exit(1);
    process.stdout.write(String(value.nodeCount));
} catch { process.exit(1); }
' 2>/dev/null) || [[ ! $count =~ ^[0-9]{1,16}$ ]]; then
        info 'ВНИМАНИЕ: автономность нод не подтверждена. Обновление продолжается; у зависимых от панели нод возможен перерыв связи.'
        return 0
    fi
    info "Непрерывность работы нод подтверждена: $count."
}
node_firewall_cleanup() {
    local record=${1:-$STATE}
    local -a cleanup_options=(--owner-root "$ROOT")
    if [[ -n $record && -f $record ]]; then
        local previous_api previous_https
        previous_api=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("apiPort",0))' "$record") || return $?
        previous_https=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$record") || return $?
        cleanup_options+=(--api-port "$previous_api" --https-port "$previous_https")
    fi
    python3 -I "$HELPER_ROOT/node_firewall.py" uninstall --owner-root "$ROOT" || return $?
    if ((${#cleanup_options[@]} > 2)); then
        python3 -I "$HELPER_ROOT/node_firewall.py" uninstall "${cleanup_options[@]}" || return $?
    fi
}
node_acl_without_panel() {
    [[ -z $PANEL_IP ]] || return 0
    node_firewall_cleanup
}
node_acl() {
    local https_port=0
    local -a site_options=()
    if [[ $PANEL_IP == managed ]]; then PANEL_IP=$(python3 -c 'import json;print(json.load(open("/etc/remnacust-node-firewall/state.json"))["panel"])') || return $?; fi
    if [[ -z $PANEL_IP ]]; then
        node_acl_without_panel || return $?
        info "IP панели не задан: правила доступа не добавляются. Доступ к TCP $PORT настройте в своём firewall."
        return 0
    fi
    if [[ -n $STATE && -f $STATE ]]; then
        https_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$STATE") || return $?
    fi
    if [[ $https_port != 0 && $(get nodeHttpRedirect 2>/dev/null) == True ]]; then site_options+=(--http-redirect); fi
    local api_port inbound_port
    api_port=$(get apiPort) || return $?
    inbound_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeInboundPort",8443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE") || return $?
    local -a control_options=(--api-port "$api_port")
    [[ -z $inbound_port ]] || control_options+=(--inbound-port "$inbound_port")
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" "${site_options[@]}" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" "${site_options[@]}" || return $?
    info "Ping разрешён с $PANEL_IP. Ограничений по портам в этом правиле нет."
    info 'Отмена ограничения: python3 /etc/remnacust-node-firewall/guard.py remove'
}
optimize_node_host() {
    [[ $COMPONENT == node && $ROOT == /opt/remnacust && $DRY_RUN == false ]] || return 0
    case "$ACTION" in install-node|upgrade-node|migrate-remnawave-node) ;; *) return 0 ;; esac
    info 'Настройка сетевых параметров хоста ноды'
    if ! bash -s -- auto >> "$LOG" 2>&1 <<'REMNACUST_NODE_OPTIMIZER'
#!/usr/bin/env bash
set -euo pipefail

action="${1:-status}"
level="${2:-balanced}"
config=/etc/sysctl.d/99-z-xera-node-optimizer.conf
state=/var/lib/xera-node-optimizer

if [[ ! -r /proc/sys/kernel/ostype ]] || [[ $(cat /proc/sys/kernel/ostype) != Linux ]]; then
    echo 'Run this command on a Linux node host.' >&2
    exit 1
fi
if [[ -f /.dockerenv ]]; then
    echo 'Run this command on the VPS host, not inside a container.' >&2
    exit 1
fi

keys=(
    net.ipv4.tcp_keepalive_time net.core.somaxconn
    net.ipv4.tcp_max_syn_backlog net.core.rmem_max net.core.wmem_max
    net.ipv4.tcp_rmem net.ipv4.tcp_wmem
    net.ipv4.tcp_congestion_control
)
declare -A baseline=()

has_key() {
    [[ -e /proc/sys/${1//./\/} ]]
}

profile() {
    case "$level" in
        none) return 0 ;;
        safe)
            cat <<'VALUES'
net.ipv4.tcp_keepalive_time=600
VALUES
            ;;
        balanced|performance)
            if [[ $level == balanced ]]; then
                cat <<'VALUES'
net.ipv4.tcp_keepalive_time=600
net.core.somaxconn=4096
net.ipv4.tcp_max_syn_backlog=4096
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.ipv4.tcp_rmem=4096 131072 16777216
net.ipv4.tcp_wmem=4096 65536 16777216
VALUES
            else
                cat <<'VALUES'
net.ipv4.tcp_keepalive_time=600
net.core.somaxconn=8192
net.ipv4.tcp_max_syn_backlog=8192
net.core.rmem_max=33554432
net.core.wmem_max=33554432
net.ipv4.tcp_rmem=4096 131072 33554432
net.ipv4.tcp_wmem=4096 65536 33554432
VALUES
            fi
            if [[ $level == performance ]] &&
                grep -qw bbr /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null; then
                printf '%s\n' 'net.ipv4.tcp_congestion_control=bbr'
            fi
            ;;
        *) echo 'Level must be safe, balanced or performance.' >&2; exit 2 ;;
    esac
}

load_baseline() {
    local key value
    baseline=()
    if [[ -f $state/baseline ]]; then
        while IFS='=' read -r key value; do
            [[ -n "$key" ]] && baseline[$key]=$value
        done < "$state/baseline"
    else
        while IFS='=' read -r key value; do
            [[ -n "$key" ]] && baseline[$key]=$value
        done < <(capture)
    fi
}

desired() {
    local key value current target
    while IFS='=' read -r key value; do
        if ! has_key "$key"; then
            printf 'Skipped unsupported key: %s\n' "$key" >&2
            continue
        fi
        current=${baseline[$key]:-}
        [[ -n $current ]] || continue
        case "$key" in
            net.ipv4.tcp_keepalive_time)
                (( current > value )) || continue
                ;;
            net.ipv4.tcp_rmem|net.ipv4.tcp_wmem)
                read -r -a parts <<< "$current"
                read -r -a target_parts <<< "$value"
                (( ${#parts[@]} == 3 && ${#target_parts[@]} == 3 )) || continue
                (( parts[2] < target_parts[2] )) || continue
                value="${parts[0]} ${parts[1]} ${target_parts[2]}"
                ;;
            net.ipv4.tcp_congestion_control)
                [[ $current != "$value" ]] || continue
                ;;
            *)
                (( current < value )) || continue
                ;;
        esac
        printf '%s=%s\n' "$key" "$value"
    done < <(profile)
}

capture() {
    local key
    for key in "${keys[@]}"; do
        if has_key "$key"; then
            printf '%s=%s\n' "$key" "$(sysctl -n "$key")"
        fi
    done
}

restore_runtime() {
    local key value
    while IFS='=' read -r key value; do
        [[ -n "$key" ]] || continue
        sysctl -w "$key=$value" >/dev/null || return 1
    done < "$1"
}

rollback_profile() {
    [[ -f $state/baseline && ! -L $state && ! -L $state/baseline && ! -L $state/original.conf && ! -L $config ]] || {
        echo 'No safe baseline to restore.' >&2; return 1;
    }
    if [[ ! -e $config ]]; then
        rm -rf -- "$state"
        echo 'No active XERA profile remains.'
        return 0
    fi
    [[ $(head -n 1 "$config") == '# XERA node optimizer:'* ]] || {
        echo 'The sysctl file is no longer managed by XERA; refusing to overwrite it.' >&2
        return 1
    }
    load_baseline
    local key value
    while IFS='=' read -r key value; do
        [[ -n "$key" && -v baseline[$key] ]] || continue
        sysctl -w "$key=${baseline[$key]}" >/dev/null
    done < "$config"
    if [[ -f $state/original.conf ]]; then
        cp -p "$state/original.conf" "$config"
    else
        rm -f "$config"
    fi
    rm -rf -- "$state"
    echo 'Original runtime values and sysctl configuration restored.'
}

ensure_conntrack() (
    local key=net.netfilter.nf_conntrack_max minimum=131072 current
    local conf=/etc/sysctl.d/99-z-remnacust-conntrack.conf
    local module=/etc/modules-load.d/remnacust-conntrack.conf
    local backup=/var/lib/remnacust-conntrack
    has_key "$key" || modprobe nf_conntrack || return 1
    current=$(sysctl -n "$key") || return 1
    [[ $current =~ ^[1-9][0-9]{0,9}$ ]] || return 1
    if (( current > minimum )); then
        echo "Preserved $key=$current"
        return 0
    fi
    [[ ! -L $conf && ! -L $module && ! -L $backup && ! -L $backup/original ]] || return 1
    [[ ! -e $conf || ( -f $conf && $(cat "$conf") == "$key=$minimum" ) ]] || return 1
    [[ ! -e $module || ( -f $module && $(cat "$module") == nf_conntrack ) ]] || return 1
    install -d -m 700 "$backup" || return 1
    [[ -e $backup/original ]] || printf '%s\n' "$current" > "$backup/original" || return 1
    [[ -d /etc/modules-load.d ]] || install -d /etc/modules-load.d || return 1
    [[ -d /etc/sysctl.d ]] || install -d /etc/sysctl.d || return 1
    staged='' loader='' created=false
    trap 'rm -f -- "$staged" "$loader"' EXIT
    if [[ ! -e $module ]]; then
        loader=$(mktemp /etc/modules-load.d/.remnacust.XXXXXX) || return 1
        printf '%s\n' nf_conntrack > "$loader" && chmod 644 "$loader" && ln "$loader" "$module" || return 1
        created=true
    fi
    if [[ ! -e $conf ]]; then
        if ! { staged=$(mktemp /etc/sysctl.d/.remnacust.XXXXXX) &&
            printf '%s\n' "$key=$minimum" > "$staged" && chmod 644 "$staged" && ln "$staged" "$conf"; }; then
            if $created; then rm -f -- "$module"; fi
            return 1
        fi
    fi
    if (( current < minimum )) && ! sysctl -w "$key=$minimum"; then
        if [[ -n $staged ]]; then rm -f -- "$conf"; fi
        if $created; then rm -f -- "$module"; fi
        return 1
    fi
    [[ $(sysctl -n "$key") == "$minimum" ]]
)

case "$action" in
    diagnose)
        printf 'Kernel: '; uname -sr
        printf 'Uptime: '; uptime -p
        printf 'Load: '; cat /proc/loadavg
        awk '/MemTotal:|MemAvailable:/ {printf "%s %s %s\n", $1, $2, $3}' /proc/meminfo
        if [[ -r /proc/net/sockstat ]]; then
            grep -E '^(sockets:|TCP:)' /proc/net/sockstat || true
        fi
        if command -v ss >/dev/null 2>&1; then ss -s; fi
        if command -v docker >/dev/null 2>&1; then
            docker ps --filter name=remnanode --format 'Node container: {{.Names}} {{.Status}}' 2>/dev/null || true
        fi
        ;;
    status)
        if [[ -r $config ]]; then
            head -n 1 "$config"
        else
            echo 'Profile: not applied'
        fi
        capture
        ;;
    preview)
        profile >/dev/null
        load_baseline
        echo "Profile: $level"
        if [[ $level == none ]]; then
            if [[ -f $state/baseline ]]; then
                echo 'Applying this level will restore the original values captured before XERA optimization.'
            else
                echo 'No XERA optimization is applied; nothing will change.'
            fi
            exit 0
        fi
        desired_values=$(desired)
        while IFS='=' read -r key value; do
            [[ -n "$key" ]] || continue
            printf '%s: %s -> %s\n' "$key" "$(sysctl -n "$key")" "$value"
        done <<< "$desired_values"
        if [[ -f $config && $(head -n 1 "$config") == '# XERA node optimizer:'* ]]; then
            while IFS='=' read -r key value; do
                [[ -n "$key" && -v baseline[$key] ]] || continue
                if ! grep -Fq "${key}=" <<< "$desired_values"; then
                    printf '%s: %s -> %s (restore previous profile)\n' "$key" "$(sysctl -n "$key")" "${baseline[$key]}"
                fi
            done < "$config"
        fi
        echo 'Only sysctl values change; Xray, Docker, routes, firewall and SSH are untouched.'
        ;;
    apply|auto)
        [[ $EUID -eq 0 ]] || { echo 'Root is required.' >&2; exit 1; }
        command -v flock >/dev/null || { echo 'flock is required.' >&2; exit 1; }
        exec 9>/run/xera-node-optimizer.lock
        flock -x 9
        if [[ $action == auto ]]; then
            ensure_conntrack || { echo 'Cannot confirm conntrack configuration.' >&2; exit 1; }
            if [[ -e $config || -e $state/baseline || -L $config || -L $state ]]; then
                echo 'Existing optimizer settings preserved.'
                exit 0
            fi
            level=$(awk '
                /^MemTotal:/ { total=$2 }
                /^MemAvailable:/ { available=$2 }
                END { print (total < 2097152 || available * 100 <= total * 15) ? "safe" : "balanced" }
            ' /proc/meminfo)
        fi
        if [[ $level == none ]]; then
            if [[ -f $state/baseline ]]; then rollback_profile; else echo 'No XERA optimization is applied.'; fi
            exit 0
        fi
        [[ ! -L $config && ! -L $state && ! -L $state/baseline && ! -L $state/original.conf ]] || {
            echo 'Symlink in state path.' >&2; exit 1;
        }
        if [[ -f $state/baseline && -f $config &&
            $(head -n 1 "$config") != '# XERA node optimizer:'* ]]; then
            echo 'The sysctl file is no longer managed by XERA; refusing to overwrite it.' >&2
            exit 1
        fi
        profile >/dev/null
        install -d -m 700 "$state"
        if [[ ! -e $state/baseline ]]; then
            capture > "$state/baseline"
            chmod 600 "$state/baseline"
            if [[ -e $config ]]; then
                cp -p "$config" "$state/original.conf"
            fi
        fi
        load_baseline
        previous=$(mktemp)
        staged=$(mktemp /etc/sysctl.d/.xera-node-optimizer.XXXXXX)
        plan=$(mktemp)
        trap 'rm -f "$previous" "$staged" "$plan"' EXIT
        capture > "$previous"
        if [[ -f $config ]]; then
            while IFS='=' read -r key value; do
                [[ -n "$key" && -v baseline[$key] ]] || continue
                if ! grep -Fq "${key}=" "$previous" && has_key "$key"; then
                    printf '%s=%s\n' "$key" "$(sysctl -n "$key")" >> "$previous"
                fi
            done < "$config"
        fi
        { printf '# XERA node optimizer: %s\n' "$level"; desired; } > "$staged"
        cp "$staged" "$plan"
        if [[ -f $config ]]; then
            while IFS='=' read -r key value; do
                [[ -n "$key" && -v baseline[$key] ]] || continue
                if ! grep -Fq "${key}=" "$staged"; then
                    printf '%s=%s\n' "$key" "${baseline[$key]}" >> "$plan"
                fi
            done < "$config"
        fi
        chmod 644 "$staged"
        if ! sysctl -p "$plan"; then
            restore_runtime "$previous" || true
            echo 'Apply failed; previous runtime values restored.' >&2
            exit 1
        fi
        if ! mv -f "$staged" "$config"; then
            restore_runtime "$previous" || true
            echo 'Could not save the sysctl profile; previous runtime values restored.' >&2
            exit 1
        fi
        echo "Applied $level. Run rollback to restore the original values."
        ;;
    rollback)
        [[ $EUID -eq 0 ]] || { echo 'Root is required.' >&2; exit 1; }
        command -v flock >/dev/null || { echo 'flock is required.' >&2; exit 1; }
        exec 9>/run/xera-node-optimizer.lock
        flock -x 9
        rollback_profile
        ;;
    *) echo 'Usage: optimizer.sh {diagnose|status|preview|apply|auto|rollback} [none|safe|balanced|performance]' >&2; exit 2 ;;
esac
REMNACUST_NODE_OPTIMIZER
    then
        info "Не удалось подтвердить сетевые настройки хоста. Нода установлена. Проверьте журнал $LOG"
    else
        info 'Настройки хоста проверены. Существующий профиль оптимизации сохранён при его наличии.'
    fi
}
deploy() {
    [[ $PANEL_IPV6_MODE_SET == false || $COMPONENT == panel ]] || die '--panel-ipv6 доступен только для панели'
    [[ $ACTION == install-panel || $ACTION == install-node || $ACTION == upgrade-node || $ACTION == migrate-remnawave-node || $PANEL_NET_ADMIN_SET == false ]] || die '--net-admin/--no-net-admin доступны для новой панели, установки, переноса или обновления ноды'
    [[ $ACTION == install-* || -z $PORT ]] || die '--port задаёт порт новой установки. Обновление и миграция сохраняют фактический порт существующего контейнера.'
    if [[ $ACTION == install-* ]]; then
        info "$ACTION · новая установка $COMPONENT"
    else info "$ACTION · настройки и данные будут сохранены"; fi
    choose_version
    confirm "Выполнить $ACTION ($VERSION)"
    prepare_host; lock_operation
    if [[ $ACTION == install-* ]]; then
        assert_fresh_target; select_fresh_target; certificate_wizard
    fi
    trap recover ERR
    release_source
    if [[ $ACTION == install-* ]]; then
        if [[ $COMPONENT == panel ]]; then panel_net_admin_wizard; else node_net_admin_wizard; fi
        if [[ $COMPONENT == panel ]]; then subscription_wizard; fi
        if [[ $COMPONENT == panel ]]; then PORT=${PORT:-3000}; else PORT=${PORT:-2222}; fi
        local -a installation_validation=(--domain "$DOMAIN" --node-domain "$NODE_DOMAIN" --port "$PORT" --project "${PROJECT:-remnacust-$COMPONENT}")
        [[ -z $PANEL_IP ]] || installation_validation+=(--key "$PANEL_IP")
        helper validate "${installation_validation[@]}"
        port_free "$PORT"
        if [[ $COMPONENT == node && -n $NODE_DOMAIN && $NODE_SITE_MODE == selfsteal ]]; then
            ((10#$PORT != 9443)) || die 'Порт 9443 зарезервирован для локального HTTPS Selfsteal. Выберите другой порт API ноды.'
            port_free 9443
        fi
        if [[ $COMPONENT == panel ]] && $SUBSCRIPTION_PAGE; then
            SUBSCRIPTION_PORT=$(choose_subscription_port "$SUBSCRIPTION_PORT" "$PORT") || return $?
        fi
        if [[ $COMPONENT == panel && $PROXY == caddy ]]; then port_free 80; port_free 443; fi
        certificate_preflight
        dns_preflight
        if [[ $COMPONENT == panel ]]; then backup_password_wizard; fi
    fi
    step "Подготовка образа $COMPONENT" prepare_image
    if [[ $ACTION == install-panel ]] && $SUBSCRIPTION_PAGE; then
        select_subscription_image
        step 'Готовый образ сайта подписки' prepare_subscription_image
    fi
    if [[ $ACTION == install-* ]]; then
        if [[ $COMPONENT == node && -z $PANEL_IP ]]; then node_acl_without_panel || return $?; fi
        obtain_certificate
        fresh_files
        helper record --state "$STATE" --version "${COMPONENT_VERSION:-${TAG#v}}" --image "$IMAGE" --running "${START_APPS[@]}"
        archive_retired_registry
        helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
        # Keep recovery commands available if first boot or certificate issuance fails.
        install_cli
        configure_panel_updates "$DEPLOY/docker-compose.yml"
        if [[ $COMPONENT == panel ]]; then step 'Защита резервных копий' initialize_panel_backups; fi
        configure_certificate
        if [[ $COMPONENT == node ]]; then node_acl; fi
        step 'Запуск установки' compose up -d --no-build
        # Compose may create its bridge only on first start. Refresh the owned
        # guard before readiness checks so container-originated traffic works.
        if [[ $COMPONENT == node && -n $PANEL_IP ]]; then node_acl; fi
    else
        if [[ $ACTION == upgrade-* && -z $DIRECTORY$CONTAINER$COMPOSE_FILE && -f $ROOT/registry/$COMPONENT.json ]]; then
            STATE="$ROOT/registry/$COMPONENT.json"; load_state
            CONTAINER=$(compose ps --all --quiet "$(get mainService)")
        fi
        if [[ -z $CONTAINER$DIRECTORY$COMPOSE_FILE ]]; then
            local -a detected=(); mapfile -t detected < <(component_containers "$COMPONENT")
            ((${#detected[@]} != 1)) || CONTAINER=${detected[0]}
        fi
        find_existing
        helper check-upgrade --source "$WORK/compose.before.json" --state "$STATE" --inspect "$WORK/project-containers.json" --version "${COMPONENT_VERSION:-${TAG#v}}" --key "$TAG" || return $?
        node_migration_wizard
        if [[ $COMPONENT == node ]]; then node_net_admin_wizard "$WORK/compose.after.json"; fi
        docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/compose.after.json" \
            --profile '*' config --format json > "$WORK/compose.environment.json"
        helper check-runtime-environment --source "$WORK/compose.environment.json" --inspect "$WORK/project-containers.json" --state "$STATE"
        if [[ $COMPONENT == panel ]]; then
            database_environment; check_writers
            step 'Проверка истории миграций и исходных ключей' database_run preflight
        fi
        report_update_progress preparation 'Проверка текущей установки' done
        report_update_progress backup 'Резервная копия текущей установки' running
        backup_current
        START_APPS=("${RUNNING_APPS[@]}")
        report_update_progress backup 'Резервная копия текущей установки' done
        configure_panel_updates "$WORK/compose.after.json"
        if [[ $COMPONENT == node ]]; then
            helper plan-node-state --source "$WORK/compose.after.json" --inspect "$WORK/container.before.json" --directory "$DEPLOY" --target "$WORK/node-state-plan.json"
        fi
        # Validate the merged candidate while the original applications run.
        docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/compose.after.json" \
            --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.validated.json"
        report_update_progress applying 'Обновление приложений' running
        panel_continuity_preflight
        CHANGED=true
        helper commit-compose --source "$WORK/compose.after.json" --state "$STATE" --directory "$BACKUP" \
            --version "${COMPONENT_VERSION:-${TAG#v}}" --key "$TAG"
        load_state
        compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.committed.json"
        python3 - "$WORK/compose.validated.json" "$WORK/compose.committed.json" <<'PY'
import json,sys
before,after=[json.load(open(path)) for path in sys.argv[1:]]
before.pop('x-remnacust-release',None);after.pop('x-remnacust-release',None)
if before!=after:raise SystemExit('Основной Compose отличается от проверенной конфигурации; обновление остановлено')
PY
        compose stop "${APPS[@]}"
        if [[ $COMPONENT == node ]]; then
            step 'Сохранение настроек и лимитов ноды' helper snapshot-node-state --source "$WORK/node-state-plan.json"
            helper preserve-node-state-rollback --source "$WORK/node-state-plan.json" --directory "$BACKUP"
            step 'Проверка совместимости обновления ноды' verify_node_image_policy
        fi
        if [[ $COMPONENT == panel ]]; then
            # Refresh the dump after all known writers have stopped. Infrastructure stays running.
            step 'Финальная копия PostgreSQL' backup_panel_data
            database_run snapshot > "$BACKUP/fingerprints.json"; backup_hashes
            DB_CHANGED=true
            step 'Совместимость старой базы' docker run --rm --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" dist/database-compatibility.js --apply
        fi
        step 'Запуск обновлённых приложений' start_selected_apps
    fi
    step 'Проверка готовности приложений' wait_ready
    if [[ $COMPONENT == node && " ${START_APPS[*]} " == *' node-nginx '* ]] && python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));sys.exit(s.get("nodeSiteMode")!="standalone" and not s.get("nodeSelfstealPort"))' "$STATE"; then
        step 'Проверка HTTPS-сайта' helper node-https --state "$STATE"
    fi
    if [[ $COMPONENT == node ]] && $NODE_NET_ADMIN; then
        local actual_capability
        actual_capability=$(node_effective_net_admin "$(compose ps --all --quiet "$(get mainService)")") || actual_capability=unknown
        if [[ $actual_capability != yes ]]; then
            info 'NET_ADMIN запрошен в Compose, но после запуска не подтверждён. Сетевые функции могут быть ограничены настройками хоста.'
        fi
    fi
    if [[ $ACTION == install-panel ]] && $SUBSCRIPTION_PAGE; then
        step 'Подключение сайта подписки' initialize_subscription_page
        START_APPS+=(remnawave-subscription-page)
    fi
    if [[ $ACTION == install-panel && $PROXY == caddy ]]; then
        if ! step 'Ожидание HTTPS панели (до 3 минут)' wait_panel_https; then https_diagnostics; return 1; fi
        if ! step 'Проверка HTTPS сайта подписки' wait_subscription_https; then https_diagnostics; return 1; fi
    fi
    if [[ $ACTION != install-* ]]; then
        docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.after.json"
        local -a compare_options=()
        if [[ $COMPONENT == node ]] && $NODE_NET_ADMIN_ADDED; then compare_options=(--key net-admin-added); fi
        helper compare --source "$WORK/container.before.json" --inspect "$WORK/container.after.json" "${compare_options[@]}"
        if [[ $COMPONENT == panel ]]; then step 'Проверка сохранности данных' verify_database; fi
    fi
    helper record --state "$STATE" --version "${COMPONENT_VERSION:-${TAG#v}}" --image "$IMAGE" --running "${START_APPS[@]}"
    helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
    if [[ $ACTION != install-* ]]; then install_cli; fi
    CHANGED=false; trap - ERR
    node_migration_finish
    if [[ $COMPONENT == panel ]] && python3 -c 'import json,sys;sys.exit(not json.load(open(sys.argv[1])).get("subscriptionMigration"))' "$STATE"; then
        if [[ " ${START_APPS[*]} " == *" $(get mainService) "* ]]; then
            step 'Перенос и проверка страницы подписки' subscription_migration_apply
            helper_file_copy "$STATE" "$ROOT/registry/$COMPONENT.json"
        else
            info 'Панель сохранена остановленной. Перенос страницы подписки отложен: запустите панель и выполните migrate-remnawave-subscription-page.'
        fi
    fi
    step 'Подготовка рабочего каталога' python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --component "$COMPONENT"
    helper_file_copy "$ROOT/registry/$COMPONENT.json" "$STATE"
    load_state
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/compose.layout.json"
    helper layout --state "$STATE" --source "$WORK/compose.layout.json"
    if ! python3 -I "$HELPER_ROOT/deployment_layout.py" --root "$ROOT" --cleanup-backups; then
        info 'Не все старые копии удалось архивировать. Рабочие файлы сохранены; повторите cleanup-backups после проверки журнала.'
    fi
    if [[ $ACTION == upgrade-* || $ACTION == migrate-remnawave-* ]]; then
        cleanup_old_images
    fi
    optimize_node_host
    completion_summary
    if [[ ${REMNACUST_MENU_COMPLETION_FD:-} == 3 ]]; then printf 'completed\n' >&3; fi
}
cleanup_old_images() {
    report_update_progress cleanup 'Очистка старых образов' running
    local cleaner="$HELPER_ROOT/image_cleanup.py"
    [[ -f $cleaner ]] || return 0
    local -a options=(--component "$COMPONENT" --keep "$IMAGE")
    [[ ! -f $WORK/project-containers.json ]] || options+=(--before "$WORK/project-containers.json")
    [[ -z $SUBSCRIPTION_IMAGE ]] || options+=(--keep "$SUBSCRIPTION_IMAGE")
    if python3 "$cleaner" "${options[@]}" >> "$LOG" 2>&1; then
        report_update_progress cleanup 'Очистка старых образов' done
        info 'Старые образы очищены; текущая и предыдущая версии сохранены'
    else
        report_update_progress cleanup 'Очистка образов отложена; обновление завершено' done
        info 'Обновление готово; очистка образов отложена, подробности в журнале'
    fi
}

completion_row() {
    if (($(terminal_width) >= 64)); then
        printf '  %s %s%s%s\n' "$1" "$BOLD" "$2" "$RESET"
    else
        terminal_text "$1" '  ' '  ' "$DIM"
        printf '    %s%s%s\n' "$BOLD" "$2" "$RESET"
    fi
}
completion_summary() {
    local -a details=()
    python3 - "$STATE" "$DOMAIN" "$NODE_DOMAIN" "$PORT" "$PROXY" "$TLS_METHOD" "$CERT_FILE" "$KEY_FILE" > "$WORK/completion-details" <<'PY'
import json,shlex,sys
from pathlib import Path
s=json.load(open(sys.argv[1]));directory=s['directory'];env={}
p=Path(directory)/'.env'
if p.is_file():
 for line in p.read_text().splitlines():
  key,sep,value=line.partition('=')
  if sep and key in {'FRONT_END_DOMAIN','PANEL_DOMAIN','NODE_PORT','SUB_PUBLIC_DOMAIN'}:env[key]=value.strip().strip('"\'')
panel=sys.argv[2] or s.get('panelDomain') or env.get('FRONT_END_DOMAIN') or env.get('PANEL_DOMAIN','')
if panel and not panel.startswith(('http://','https://')):panel='https://'+panel
tls=s.get('tls',{})
subscriptions=s.get('subscriptionUrls',[])
primary=env.get('SUB_PUBLIC_DOMAIN','')
if primary:
 primary=primary if primary.startswith(('http://','https://')) else 'https://'+primary
 subscriptions=[primary]+[url for url in subscriptions[1:] if url!=primary]
files=s.get('composeFiles',[])
setup_command=''
if s.get('component')=='panel' and files and s.get('project') and s.get('mainService'):
 args=['docker','compose','--project-name',s['project'],'--project-directory',directory]
 for file in files:
  args.extend(['-f',file])
 args.extend(['exec','-T',s['mainService'],'node','/opt/app/dist/admin-setup-token.js'])
 setup_command=shlex.join(args)
for value in [directory,panel,sys.argv[3] or s.get('nodeDomain',''),s.get('apiPort') or s.get('nodePort') or s.get('port') or sys.argv[4] or env.get('NODE_PORT',''),s.get('proxy',sys.argv[5]),tls.get('method',sys.argv[6]),tls.get('certificate',sys.argv[7]),tls.get('key',sys.argv[8]),', '.join(files),', '.join(subscriptions),setup_command]:
 print(str(value).replace('\n',' ').replace('\r',' '))
PY
    mapfile -t details < "$WORK/completion-details"
    local directory=${details[0]} url=${details[1]} node_domain=${details[2]} port=${details[3]} proxy=${details[4]} method=${details[5]} certificate=${details[6]} key=${details[7]}
    local heading='Установка завершена'
    case "$ACTION" in upgrade-*) heading='Обновление завершено';; migrate-*) heading='Перенос завершён';; esac
    terminal_section "$heading"
    completion_row 'Компонент:' "$COMPONENT v${COMPONENT_VERSION:-${TAG#v}} · установщик $TAG"
    if [[ $COMPONENT == panel ]]; then
        if [[ -n $url ]]; then completion_row 'Адрес входа:' "$url"
        else completion_row 'Адрес входа:' 'Ваш прежний домен панели'; fi
        if [[ -n ${details[9]} ]]; then
            local -a subscriptions=()
            IFS=',' read -r -a subscriptions <<< "${details[9]}"
            completion_row 'Сайт подписки:' "${subscriptions[0]}"
            if ((${#subscriptions[@]} > 1)); then completion_row 'Дополнительный адрес:' "${subscriptions[1]# }"; fi
        fi
        if [[ $ACTION == install-panel ]]; then
            completion_row 'Администратор:' 'Создайте аккаунт при первом входе'
            completion_row 'Пароль аккаунта:' 'От 24 символов: A–Z, a–z и цифры'
            if [[ -n ${details[10]} ]]; then
                completion_row 'Токен настройки администратора:' 'Если форма запрашивает токен, выполните команду и вставьте полученное значение'
                completion_row 'Команда на сервере:' "${details[10]}"
            fi
            if [[ -f $directory/backup-password.txt && ! -L $directory/backup-password.txt ]]; then
                completion_row 'Пароль резервных копий:' "$(cat "$directory/backup-password.txt")"
                completion_row 'Сохранён в файле:' "$directory/backup-password.txt · доступ только root"
                completion_row 'Резервные копии:' 'Используйте этот пароль для открытия раздела и расшифровки копий; сохраните отдельно от сервера'
            fi
        else completion_row 'Авторизация:' 'Прежние имя пользователя и пароль'; fi
        if [[ $proxy == caddy ]]; then completion_row 'HTTPS:' 'Caddy в Docker'
        else
            completion_row 'HTTPS:' 'Ваш существующий Nginx/Caddy'
            completion_row 'Сертификат:' 'Путь указан в конфигурации вашего proxy; установщик его не меняет'
        fi
        if [[ -n $(managed_subscription_options) ]]; then
            completion_row 'Сайт подписки установлен:' 'Токен только для чтения подписок и оформления'
            completion_row 'Настройки сайта:' "$directory/subscription.env · доступ только root"
            if [[ $proxy == existing ]]; then
                completion_row 'Upstream сайта:' "http://127.0.0.1:$(get subscriptionPort) · для обоих доменов сайта"
                completion_row 'Пример Caddy:' "$directory/Caddyfile · внутри Docker; для системного proxy используйте loopback upstream"
            fi
        fi
    else
        local addresses address
        if addresses=$(server_addresses 2>/dev/null); then
            while IFS= read -r address; do
                completion_row 'Адрес API ноды:' "$address"
            done <<< "$addresses"
        else completion_row 'Адрес API ноды:' 'Публичный IP этого сервера'; fi
        completion_row 'Порт API ноды:' "TCP ${port:-2222}"
        completion_row 'Нода в панели:' 'Ноды → создать/редактировать → адрес API, порт API и профиль'
        completion_row 'Прямой хост:' 'адрес ноды и порт входа Xray'
        completion_row 'Хост в каскаде:' 'публичный адрес и порт первого прокси'
        completion_row 'PROXY protocol:' 'acceptProxyProtocol=true только когда предыдущий прокси отправляет PROXY'
        completion_row 'SSH:' 'Отдельный порт доступа к серверу; установщик его не меняет'
        [[ -z $node_domain ]] || completion_row 'TLS/XHTTP домен:' "$node_domain"
        local site_mode site_port inbound_port
        site_mode=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSiteMode","selfsteal"))' "$STATE")
        if [[ $site_mode == standalone ]]; then
            site_port=$(get nodeSitePort); inbound_port=$(get nodeInboundPort)
            completion_row 'Публичный HTTPS-сайт:' "https://$node_domain:$site_port/"
            completion_row 'Вход Xray в профиле:' "TCP $inbound_port"
            if [[ $(get nodeHttpRedirect 2>/dev/null) == True ]]; then
                completion_row 'HTTP-редирект:' "домен и IP на TCP 80 → https://$node_domain:$site_port/"
            fi
            local loopback_port
            if loopback_port=$(get nodeSelfstealPort 2>/dev/null) && [[ -n $loopback_port ]]; then
                completion_row 'Локальный HTTPS Selfsteal:' "127.0.0.1:$loopback_port"
                completion_row 'REALITY target:' "127.0.0.1:$loopback_port · xver: 0"
            else
                completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
            fi
        elif site_port=$(get nodeSelfstealPort 2>/dev/null) && [[ -n $site_port ]]; then
            completion_row 'Локальный HTTPS Selfsteal:' "127.0.0.1:$site_port"
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
        fi
        if [[ $ACTION == install-node ]]; then completion_row 'Ключ ноды:' "$directory/.env · SECRET_KEY"
        else completion_row 'Ключ ноды:' 'Сохранён из прежнего контейнера · SECRET_KEY в Compose'; fi
    fi
    completion_row 'Карта файлов:' "$directory/FILES.txt (скрытые .env: ls -la)"
    completion_row 'Файл настроек:' "$directory/.env"
    [[ -z ${details[8]:-} ]] || completion_row 'Compose:' "${details[8]}"
    if [[ -n $certificate ]]; then
        completion_row 'Исходный сертификат:' "$certificate"
        completion_row 'Исходный ключ TLS:' "$key"
        completion_row 'Копия сертификата:' "$directory/certs/fullchain.pem"
        completion_row 'Копия ключа TLS:' "$directory/certs/privkey.pem"
        if [[ $COMPONENT == node ]]; then completion_row 'В Xray:' '/var/lib/remnacust/tls/fullchain.pem и /var/lib/remnacust/tls/privkey.pem'; fi
        if [[ $method == existing ]]; then completion_row 'После продления:' "remnacust renew-$COMPONENT-certificate"
        else completion_row 'Продление TLS:' "remnacust-acme-$(get project).timer"; fi
    elif [[ $COMPONENT == panel && $proxy == caddy ]]; then
        completion_row 'Сертификат:' 'Caddy получает и продлевает автоматически; хранилище /data в контейнере caddy'
    fi
    completion_row 'Состояние:' "remnacust status --component $COMPONENT"
    completion_row 'Журнал приложений:' "remnacust logs --component $COMPONENT"
    [[ -z $LOG ]] || completion_row 'Журнал установки:' "$LOG"
    printf '\n'
}
helper_file_copy() {
    python3 - "$HELPER" "$1" "$2" <<'PY'
import importlib.util,sys
spec=importlib.util.spec_from_file_location('installer_runtime',sys.argv[1]);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
m.write(sys.argv[3],m.load(sys.argv[2]))
PY
}
service_action() {
    if [[ $ACTION == uninstall-* ]]; then
        command -v python3 >/dev/null || die 'Для удаления нужен python3'
        command -v docker >/dev/null || die 'Docker недоступен'
        lock_operation; uninstall_component; return
    fi
    if [[ $ACTION != status || -n $COMPONENT ]]; then
        COMPONENT=${COMPONENT:-panel}; assert_not_uninstalled
    fi
    installed_helper; lock_operation
    if [[ $ACTION == status && -z $COMPONENT ]]; then
        local item found=false
        for item in panel node; do if [[ -f $ROOT/registry/$item.json ]]; then STATE="$ROOT/registry/$item.json"; load_state; compose ps --all; found=true; fi; done
        python3 -I "$HELPER_ROOT/subscription_pages.py" list --root "$ROOT" > "$WORK/managed-page-status.json"
        if [[ $(cat "$WORK/managed-page-status.json") != '[]' ]]; then cat "$WORK/managed-page-status.json"; found=true; fi
        $found || info 'Нет зарегистрированных установок'; return 0
    fi
    COMPONENT=${COMPONENT:-panel}; STATE="$ROOT/registry/$COMPONENT.json"
    if [[ ! -f $STATE ]]; then
        IMAGE=discovery-only
        find_existing
    else load_state; fi
    assert_not_uninstalled
    case "$ACTION" in
        status) compose ps --all;;
        check-panel)
            DOMAIN=${DOMAIN:-$(get panelDomain)}
            [[ -n $DOMAIN ]] || die 'Домен не записан в старой установке; укажите check-panel --domain DOMAIN'
            PROXY=$(get proxy)
            TLS_METHOD=$(python3 - "$STATE" <<'PY'
import json,sys
print(json.load(open(sys.argv[1])).get('tls',{}).get('method','auto'))
PY
            )
            if [[ $PROXY == caddy && $TLS_METHOD == auto ]]; then check_dns "$DOMAIN" || return 1; fi
            if [[ $PROXY == caddy && $TLS_METHOD == auto && -n $(managed_subscription_options) ]]; then
                local checked_hosts host; local -a subscription_hosts=()
                checked_hosts=$(helper subscription-domains --domain "$DOMAIN" --subscription-urls "$(managed_subscription_options)") || return 1
                mapfile -t subscription_hosts <<< "$checked_hosts"
                for host in "${subscription_hosts[@]}"; do check_dns "$host" || return 1; done
            fi
            if ! step 'Ожидание HTTPS панели (до 3 минут)' wait_panel_https; then https_diagnostics; return 1; fi
            if ! step 'Проверка HTTPS сайта подписки' wait_subscription_https; then https_diagnostics; return 1; fi
            info "✓ Панель отвечает по HTTPS: https://$DOMAIN";;
        logs) compose logs --tail 100 --no-color "${APPS[@]}" "${EXTRAS[@]}";;
        start)
            mapfile -t START_APPS < <(get runningApplications)
            ((${#START_APPS[@]})) || START_APPS=("${APPS[@]}")
            local extra
            for extra in "${EXTRAS[@]}"; do [[ " ${START_APPS[*]} " == *" $extra "* ]] || START_APPS+=("$extra"); done
            if [[ $COMPONENT == panel && -n $(managed_subscription_options) ]]; then
                [[ " ${START_APPS[*]} " == *' remnawave-subscription-page '* ]] || START_APPS+=(remnawave-subscription-page)
            fi
            if [[ $COMPONENT == panel && -n $(managed_subscription_options) && ! -s $DEPLOY/subscription.env ]]; then
                local -a bootstrap_apps=()
                for extra in "${START_APPS[@]}"; do [[ $extra == remnawave-subscription-page ]] || bootstrap_apps+=("$extra"); done
                local -a START_APPS=("${bootstrap_apps[@]}")
                compose up -d --no-build --pull never "${START_APPS[@]}"
                wait_ready
                step 'Подключение сайта подписки' initialize_subscription_page
            else compose up -d --no-build --pull never "${START_APPS[@]}"; fi
            ;;
        stop) confirm 'Остановить приложения'; compose stop "${APPS[@]}" "${EXTRAS[@]}";;
        restart) confirm 'Перезапустить приложения'; compose restart "${APPS[@]}" "${EXTRAS[@]}";;
        backup-panel)
            docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.before.json"
            IMAGE=$(get image); database_environment; backup_current;;
        restore-panel) restore_panel;;
        renew-node-certificate|renew-panel-certificate) renew_certificate;;
        uninstall-panel|uninstall-node) uninstall_component;;
        *) die 'Неизвестное действие обслуживания';;
    esac
}
uninstall_component() {
    local -a ids=() removed=()
    local snapshot="$ROOT/backups/uninstall-$COMPONENT-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    if [[ $COMPONENT == node ]]; then installed_helper || return $?; fi
    docker ps --all --quiet --no-trunc > "$WORK/uninstall-inventory.ids" || die 'Не удалось проверить Docker; удаление не выполнялось'
    mapfile -t ids < "$WORK/uninstall-inventory.ids"
    if ((${#ids[@]})); then docker inspect "${ids[@]}" > "$WORK/uninstall-inventory.json" || die 'Не удалось прочитать контейнеры; повторите удаление'
    else printf '[]' > "$WORK/uninstall-inventory.json"; fi
    python3 - "$WORK/uninstall-inventory.json" "$ROOT/registry/$COMPONENT.json" "$COMPONENT" "$DIRECTORY" "$CONTAINER" "$PROJECT" "$COMPOSE_FILE" "$ROOT" "$WORK" <<'PY'
import json,re,sys
from pathlib import Path
inventory,registry,kind,directory,container,project,compose_file,root,work=sys.argv[1:]
all_containers=json.load(open(inventory));record={};registry_path=Path(registry)
if registry_path.is_symlink():raise SystemExit('Запись установки не должна быть символьной ссылкой')
if registry_path.is_file():
 try:record=json.loads(registry_path.read_text())
 except (ValueError,OSError):record={}
 if not isinstance(record,dict) or record.get('component')!=kind:record={}
def labels(c):return c.get('Config',{}).get('Labels') or {}
def group(c):return labels(c).get('com.docker.compose.project','')
def service(c):return labels(c).get('com.docker.compose.service','')
def image(c):return c.get('Config',{}).get('Image','')
def protected(c):return image(c).split('@')[0].rsplit('/',1)[-1].split(':')[0] in {'caddy','nginx','nginx-proxy','nginx-proxy-manager','traefik','postgres','postgresql','valkey','redis'}
def app(c):
 env=dict(v.split('=',1) for v in c.get('Config',{}).get('Env',[]) if '=' in v)
 return not protected(c) and (service(c)==('remnawave' if kind=='panel' else 'remnanode') or ('remnacust-'+kind) in image(c) or (kind=='panel' and env.get('INSTANCE_TYPE') in {'api','processor','scheduler'}))
def working(c):
 value=labels(c).get('com.docker.compose.project.working_dir','')
 return str(Path(value).resolve()) if value else ''
selector=directory or (str(Path(compose_file).resolve().parent) if compose_file else '')
if selector:selector=str(Path(selector).resolve())
expected='remnacust-'+kind
explicit=[]
if container:
 explicit=[c for c in all_containers if c['Id'].startswith(container) or c.get('Name','').lstrip('/')==container]
 if len(explicit)!=1:raise SystemExit('Контейнер не найден либо идентификатор неоднозначен')
 if not app(explicit[0]) and not (group(explicit[0])==expected or labels(explicit[0]).get('io.remnacust.installer-managed')==kind):raise SystemExit('Указанный контейнер не принадлежит выбранному компоненту')
 project=group(explicit[0]) or ''
 if selector and working(explicit[0])!=selector:raise SystemExit('Указанный каталог не совпадает с контейнером')
elif project:
 explicit=[c for c in all_containers if group(c)==project and (not selector or working(c)==selector)]
elif record.get('project') and (not selector or str(Path(record.get('directory','')).resolve())==selector):
 project=record['project']
 explicit=[c for c in all_containers if group(c)==project]
else:
 candidates=[c for c in all_containers if (not selector or working(c)==selector) and (group(c)==expected or labels(c).get('io.remnacust.installer-managed')==kind or (app(c) and 'remnacust-'+kind in image(c)))]
 projects={group(c) for c in candidates if group(c)}
 if len(projects)>1:raise SystemExit('Найдено несколько установок: укажите --container или --directory')
 project=next(iter(projects),'')
 explicit=candidates
if project:
 peers=[c for c in all_containers if group(c)==project]
 anchors=[c for c in explicit if app(c)]
 same_record=record.get('project')==project
 owned=record.get('ownedServices') if same_record else None
 if owned is not None and (not isinstance(owned,list) or any(not isinstance(v,str) or not v or v.startswith('-') for v in owned)):raise SystemExit('Неверный список собственных сервисов в записи установки')
 if owned is not None:
  selected=[c for c in peers if service(c) in owned or (kind=='node' and service(c)=='node-nginx' and service(c) in record.get('extraServices',[]) and labels(c).get('io.remnacust.installer-managed')=='node')]
 elif project==expected:selected=peers
 else:
  app_images={image(c) for c in anchors}
  selected=[c for c in peers if labels(c).get('io.remnacust.installer-managed')==kind or (app(c) and (image(c) in app_images or service(c) in record.get('applications',[])))]
else:selected=explicit
if not selected and not record and not selector:raise SystemExit('Не найдены контейнеры компонента; укажите --container или --directory')
if any(not re.fullmatch(r'[a-f0-9]{64}',c.get('Id','')) for c in selected):raise SystemExit('Некорректный идентификатор контейнера')
anchor=next((c for c in selected if app(c)),selected[0] if selected else {})
path=selector or (record.get('directory') if record.get('project')==project else '') or working(anchor) or str(Path(root)/kind)
path=str(Path(path).resolve())
if path in {'/','/opt','/usr','/etc','/root'}:raise SystemExit('Небезопасный каталог установки')
files=record.get('composeFiles',[]) if record.get('project')==project else []
if not files:
 files=[str((Path(path)/f).resolve()) for f in labels(anchor).get('com.docker.compose.project.config_files','').split(',') if f]
if compose_file:files=[str(Path(compose_file).resolve())]
state=record.copy() if record.get('project')==project else {}
proxies=[service(c) for c in selected if image(c).split('@')[0].rsplit('/',1)[-1].split(':')[0] in {'caddy','nginx'} and service(c)]
state.update({'schema':1,'component':kind,'directory':path,'project':project or expected,'composeFiles':files,'mainService':state.get('mainService') or service(anchor),'applications':state.get('applications') or list(dict.fromkeys(service(c) for c in selected if app(c) and service(c))),'extraServices':state.get('extraServices',proxies),'image':state.get('image') or image(anchor),'uninstalled':True,'recoverable':False,'reinstallOnly':True})
if 'runningApplications' not in state:state['runningApplications']=list(dict.fromkeys(service(c) for c in selected if c.get('State',{}).get('Running') and service(c) and (app(c) or service(c) in proxies)))
if not state.get('ownedServices'):state['ownedServices']=list(dict.fromkeys(service(c) for c in selected if service(c)))
p=Path(work)
(p/'uninstall-containers.json').write_text(json.dumps(selected,indent=2)+'\n')
(p/'uninstall-state.json').write_text(json.dumps(state,indent=2)+'\n')
(p/'uninstall-targets.ids').write_text(''.join(c['Id']+'\n' for c in selected))
PY
    mapfile -t removed < "$WORK/uninstall-targets.ids"
    info "Будут удалены контейнеры $COMPONENT (${#removed[@]}):"
    python3 - "$WORK/uninstall-containers.json" <<'PY'
import json,sys
for c in json.load(open(sys.argv[1])):print('    '+c.get('Name',c['Id']).lstrip('/'))
PY
    confirm "Удалить контейнеры $COMPONENT. Томы, БД, файлы и сертификаты сохраняются"
    install -d -m 0700 "$snapshot"
    install -m 0600 "$WORK/uninstall-containers.json" "$snapshot/containers.json"
    install -m 0600 "$WORK/uninstall-state.json" "$snapshot/state.json"
    [[ ! -f $ROOT/registry/$COMPONENT.json ]] || install -m 0600 "$ROOT/registry/$COMPONENT.json" "$snapshot/registry.before.json"
    if ((${#removed[@]})); then step 'Удаление найденных контейнеров' remove_container_ids "${removed[@]}"; fi
    python3 - "$WORK/uninstall-state.json" "$snapshot" "$ROOT/registry/$COMPONENT.json" <<'PY'
import json,os,sys
from pathlib import Path
p=Path(sys.argv[1]);s=json.loads(p.read_text());s['uninstallSnapshot']=sys.argv[2]
directory=Path(s['directory'])
if directory.is_dir() and not directory.is_symlink():(directory/'.remnacust-uninstalled').touch(mode=0o600)
target=Path(sys.argv[3]);pending=target.with_suffix('.json.pending')
pending.write_text(json.dumps(s,indent=2)+'\n');pending.chmod(0o600);os.replace(pending,target)
print('Данные и прежний каталог: '+s['directory'])
print('Повторная установка: remnacust install-'+s['component'])
PY
    if [[ $COMPONENT == node ]]; then
        local renewal_project
        node_firewall_cleanup "$WORK/uninstall-state.json" || return $?
        renewal_project=$(python3 -c 'import json,re,sys;p=json.load(open(sys.argv[1]))["project"];assert re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,62}",p);print(p)' "$WORK/uninstall-state.json") || return $?
        if [[ -f /etc/systemd/system/remnacust-acme-$renewal_project.timer && ! -L /etc/systemd/system/remnacust-acme-$renewal_project.timer ]]; then
            systemctl disable --now "remnacust-acme-$renewal_project.timer" || return $?
        fi
    fi
    info "$COMPONENT удалён. Копия описаний контейнеров: $snapshot"
}
remove_container_ids() {
    # IDs are immutable; never remove by a name that another process can reuse.
    docker stop --time 30 "$@" || true
    docker rm --force "$@" || true
    docker ps --all --quiet --no-trunc > "$WORK/uninstall-after.ids" || return 1
    python3 - "$WORK/uninstall-after.ids" "$@" <<'PY'
import sys
remaining=set(open(sys.argv[1]).read().splitlines()).intersection(sys.argv[2:])
if remaining:raise SystemExit('Docker не удалил все выбранные контейнеры; данные и запись установки сохранены')
PY
}
restore_panel() {
    [[ -n $BACKUP && -d $BACKUP && ! -L $BACKUP ]] || die 'Укажите --backup с каталогом копии'
    local requested; requested=$(realpath "$BACKUP")
    helper verify-backup --directory "$requested"
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.before.json"
    IMAGE=$(python3 - "$WORK/container.before.json" <<'PY'
import json,re,sys
image=json.load(open(sys.argv[1]))[0]['Image']
if not re.fullmatch(r'sha256:[a-f0-9]{64}',image):raise SystemExit('Не определён установленный образ панели')
print(image)
PY
    )
    helper_file_copy "$STATE" "$WORK/restore-current-state.json"
    compose --profile '*' config --no-interpolate --no-env-resolution --format json > "$WORK/restore-current-compose.json"
    compose --profile '*' config --no-env-resolution --format json > "$WORK/restore-environment-paths.json"
    compose --profile '*' config --format json > "$WORK/restore-current-effective.json"
    helper plan-panel-data-restore --source "$WORK/restore-current-compose.json" --state "$WORK/restore-current-state.json" \
        --roles "$WORK/restore-current-effective.json" --environment-source "$WORK/restore-environment-paths.json" \
        --current-inspect "$WORK/container.before.json" --directory "$requested" --image "$IMAGE" \
        --plan "$WORK/panel-restore-plan.json" --target "$WORK/panel-restore-compose.json"
    docker compose --project-name "$PROJECT" --project-directory "$DEPLOY" -f "$WORK/panel-restore-compose.json" --profile '*' config --quiet
    confirm "Восстановить данные и ключи из $requested; установленная версия и подключения сохранятся"
    database_environment; check_writers
    backup_current; info "Копия текущей БД перед восстановлением: $BACKUP"
    compose stop "${APPS[@]}"
    # Do not start an old panel against a partially restored database on failure.
    CHANGED=true; DB_CHANGED=true; trap recover ERR
    helper validate-panel-data-restore --source "$WORK/panel-restore-plan.json"
    python3 - "$WORK/panel-restore-plan.json" "$WORK/database.env" <<'PY'
import json,pathlib,sys
values=json.load(open(sys.argv[1]))['database']
if set(values)!={'DATABASE_URL','APP_SECRET'} or any('\n' in v or '\r' in v for v in values.values()):raise SystemExit('Некорректные данные восстановления')
pathlib.Path(sys.argv[2]).write_text(''.join(k+'='+v+'\n' for k,v in values.items()))
PY
    RESTORE_DUMP="$requested/database.dump"
    step 'Восстановление схемы и данных одной транзакцией' restore_dump
    # Persist the restored signing identity even if a later migration fails.
    # Creating the API container stopped makes the next backup/restore inspect
    # the correct key without publishing an API or starting dependent services.
    helper commit-panel-data-restore --source "$WORK/panel-restore-plan.json" --state "$WORK/panel-restored-state.json"
    STATE="$WORK/panel-restored-state.json"; load_state
    helper_file_copy "$STATE" "$ROOT/registry/panel.json"
    compose up --no-start --no-deps --no-build --pull never "$(get mainService)"
    refresh_restored_update_identity
    step 'Совместимость восстановленной базы' docker run --rm --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" dist/database-compatibility.js --apply
    step 'Защита резервов после восстановления' quarantine_restored_quotas
    refresh_restored_subscription_page
    load_restore_apps
    if ((${#START_APPS[@]})); then
        compose up -d --no-deps --no-build --pull never "${START_APPS[@]}"
        step 'Проверка восстановленной панели' wait_ready
    else
        info 'База восстановлена; приложения остаются остановленными'
    fi
    BACKUP=$requested
    if [[ -f $BACKUP/fingerprints.json ]]; then step 'Проверка данных восстановленной панели' verify_database; fi
    helper_file_copy "$STATE" "$ROOT/registry/panel.json"; CHANGED=false; trap - ERR
    info 'Копия восстановлена'
}


refresh_restored_update_identity() {
    [[ -e $ROOT/update-agent.json || -L $ROOT/update-agent.json ]] || return 0
    local script="${HELPER%/*}/update-agent.py"
    [[ -f $script ]] || die 'Не найден помощник обновления панели'
    docker inspect "$(compose ps --all --quiet "$(get mainService)")" > "$WORK/container.restored.json"
    python3 "$script" --root "$ROOT" restore-identity --inspect "$WORK/container.restored.json"
}

refresh_restored_subscription_page() {
    local count script token_uuid
    count=$(python3 -c 'import json,sys;print(len(json.load(open(sys.argv[1])).get("subscriptionServices",[])))' "$WORK/panel-restore-plan.json")
    [[ $count != 0 ]] || return 0
    script="${HELPER%/*}/subscription.cjs"
    [[ -f $script ]] || die 'Не найден помощник настройки сайта подписки'
    token_uuid=$(get subscriptionTokenUuid)
    # Credential stdout must never enter the operation log. Provisioning honors
    # token expiry/scope revocations and does not start the page or API.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --env "REMNACUST_SUBSCRIPTION_TOKEN_UUID=$token_uuid" --entrypoint node "$IMAGE" - \
        < "$script" > "$WORK/subscription-token.txt"
    chmod 600 "$WORK/subscription-token.txt"
    helper restore-panel-subscription-token --plan "$WORK/panel-restore-plan.json" --source "$WORK/subscription-token.txt"
    rm -f -- "$WORK/subscription-token.txt"
}

quarantine_restored_quotas() {
    # Called with all panel writers stopped, after migration and before start.
    # Existing node reserves keep working; restored SQL cannot mint fresh credit.
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" --entrypoint node "$IMAGE" - <<'JS'
const {spawnSync}=require('node:child_process');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const sql="DO $$ BEGIN IF to_regprocedure('public.xera_quarantine_restored_quotas()') IS NOT NULL THEN PERFORM public.xera_quarantine_restored_quotas(); END IF; END $$";
const result=spawnSync('psql',['--quiet','--set','ON_ERROR_STOP=on','-c',sql],{env,stdio:'inherit'});process.exit(result.status??1);
JS
}
restore_dump() {
    docker run --rm -i --network "$(cat "$WORK/database.network")" --env-file "$WORK/database.env" \
        --mount "type=bind,src=$RESTORE_DUMP,dst=/tmp/database.dump,readonly" --entrypoint node "$IMAGE" - <<'JS'
const {spawnSync,spawn}=require('node:child_process'),fs=require('node:fs');const u=new URL(process.env.DATABASE_URL);
const env={...process.env,PGHOST:u.hostname,PGPORT:u.port||'5432',PGUSER:decodeURIComponent(u.username),PGPASSWORD:decodeURIComponent(u.password),PGDATABASE:decodeURIComponent(u.pathname.slice(1))};
if(u.searchParams.has('sslmode'))env.PGSSLMODE=u.searchParams.get('sslmode');
const schemas=spawnSync('psql',['-At','-c',"SELECT count(*) FROM pg_namespace WHERE nspname !~ '^pg_' AND nspname NOT IN ('public','information_schema')"],{env,encoding:'utf8'});
if(schemas.status!==0||schemas.stdout.trim()!=='0'){console.error('Automatic restore requires a dedicated database with only the public user schema');process.exit(1)}
const sql='/tmp/restore.sql';const generated=spawnSync('pg_restore',['--file',sql,'/tmp/database.dump'],{env,stdio:'inherit'});
if(generated.status!==0)process.exit(generated.status??1);
const fd=fs.openSync(sql,'r'),head=Buffer.alloc(65536),count=fs.readSync(fd,head,0,head.length,0);fs.closeSync(fd);const prefix=head.subarray(0,count).toString('utf8');
const create=/^CREATE SCHEMA (?:public|"public");$/m.test(prefix)?'':'CREATE SCHEMA public;\n';
const child=spawn('psql',['--quiet','--set','ON_ERROR_STOP=on'],{env,stdio:['pipe','inherit','inherit']});
child.on('error',()=>process.exit(1));child.stdin.on('error',()=>{});
child.stdin.write('BEGIN;\nDROP SCHEMA public CASCADE;\n'+create);
const input=fs.createReadStream(sql);input.on('error',()=>{child.stdin.destroy();process.exitCode=1});
input.pipe(child.stdin,{end:false});input.on('end',()=>child.stdin.end('\nCOMMIT;\n'));
child.on('close',code=>process.exit(code??1));
JS
}

renew_certificate() {
    local domain certificate key
    local -a subscription_options=(); local subscriptions
    subscriptions=$(managed_subscription_options)
    [[ -z $subscriptions ]] || subscription_options=(--subscription-urls "$subscriptions")
    local -a tls_paths=()
    domain=$(get nodeDomain); [[ $COMPONENT != panel ]] || domain=$(get panelDomain)
    [[ -n $domain ]] || die 'У этой установки нет управляемого сертификата'
    if [[ -n ${RENEWED_LINEAGE:-} ]]; then
        [[ $(python3 - "$STATE" <<'PY'
import json,sys
print(json.load(open(sys.argv[1])).get('uninstalled',False))
PY
        ) != True ]] || return 0
    fi
    if ! tls_helper paths --state "$STATE" > "$WORK/tls-paths"; then
        # Compatibility with node certificates installed before TLS metadata was introduced.
        [[ $COMPONENT == node ]] || die 'Caddy панели сам продлевает автоматический сертификат'
        certificate="/etc/letsencrypt/live/$domain/fullchain.pem"; key="/etc/letsencrypt/live/$domain/privkey.pem"
    else
        mapfile -t tls_paths < "$WORK/tls-paths"; certificate=${tls_paths[0]}; key=${tls_paths[1]}
    fi
    if [[ -n ${RENEWED_LINEAGE:-} && $(realpath -m "$RENEWED_LINEAGE") != $(realpath -m "$(dirname "$certificate")") ]]; then return 0; fi
    tls_helper copy --domain "$domain" --certificate "$certificate" --key "$key" --directory "$DEPLOY" "${subscription_options[@]}"
    if [[ $COMPONENT == panel ]]; then
        compose exec -T caddy caddy reload --force --config /etc/caddy/Caddyfile --adapter caddyfile
        info 'Сертификат обновлён; Caddy перечитал конфигурацию'
    else compose restart "${EXTRAS[@]}" "${APPS[@]}"; info 'Сертификат обновлён; Nginx и нода перезапущены'; fi
}
migrate_marzban() {
    prepare_host; lock_operation; release_source
    [[ -n $MARZBAN_URL ]] || MARZBAN_URL=$(ask_required 'URL Marzban (https://...)')
    [[ -n $DESTINATION_URL ]] || DESTINATION_URL=$(ask_required 'URL установленной Remnacust (https://...)')
    [[ -n $INTERNAL_SQUAD ]] || INTERNAL_SQUAD=$(ask_required 'UUID внутреннего сквада в Remnacust')
    local output; output="$ROOT/backups/marzban-$(date -u +%Y%m%dT%H%M%SZ)-$$"
    local -a args=(--source-url "$MARZBAN_URL" --destination-url "$DESTINATION_URL" --internal-squad "$INTERNAL_SQUAD" --quota-mode "$QUOTA_MODE" --output "$output")
    $YES && args+=(--yes); $DRY_RUN && args+=(--dry-run); $PRESERVE_SUBHASH && args+=(--preserve-subhash)
    python3 "$HELPER_ROOT/marzban.py" "${args[@]}"
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi

# REMNACUST_HELPERS_V1
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGgAxINkixpz2OwZWmyyTbJnNObQ2EJVgSw1gIJRANlUixGWvXvvjfDG9S/Y+4j7
# DATA B2yvda31WtJf6P5He175qiqQ7JE1jl2rbQ0BVFbmyZMnzztPHh7s7R+d7n/v9/mvCf96nQ79hX/u31az3Wr31G/ye6/f7XzPb37v
# DATA O/i3zBbBHIb83r/Pf58fvfJ3nz/fPzn2P98/2j/ZPfRfvvrs8GDPP2TK8L6M51mSTv2Nur/l/0kwXQbzW7/dbHc9by+d3c6Ty6uF
# DATA X92r0W/+STyZBjfBdez/8GqxmGXbT55cJour5bARppMnc/X0R97+dTy/Taexn2T+LJ5PksUijvxF6ofQqR9MIz9KssU8GS4XsQ9t
# DATA h8EimeDDJM68dOQvruDFcRLG0yz2ozRcTuLpou5Dcz+8CqaXyfTSTxbY+zRd+MF4nN7EUcPzfPn3ch4Hk+E49ryzq9gnNIxG8Tz1
# DATA P4+n8TwY+y+XQ+jeP5QhoKPAH83juE4QjuPRQg8/Sudelo4WN8E8JtDTxVU8918n0yjzAdabdP46q/vZLA6TURICMLd+FGfJ5ZSn
# DATA DJ0s57EXpilgAuYJ2L4BpMEcYxhsMllOk8Wtn0z5hwBGhE6n8QL79bN4Dujx1fgNnpCAliFs/iTNFn4JgLN5EC4QHobQx6cKLg/g
# DATA WgSvoflNcOvfpss5zT5KJwhxdqV6ImTHBBl10vD9z24B6uliHmSLuocvlqOUx0umi3gaMR4ugbYC+B7nx/MK4wEOkSqQMgnFAUwm
# DATA vZwHk/V16GiCgCNOkQSA6IIEWmF3ZpkQL9hJssj8JeAwA8R9dRUD5mNcqOA19oqvaMTV8RG+Oo+BUOZIYDCUAFlHMvNmc5gaYOD4
# DATA gUnbi29gXVwFC5y5d4X7BzFqYdzaDbwJCvD5VcHP/JJJEnqY+MkIuwR6yq5qdT0EzCGMk2t8eTkPscsIiGoOxDX1L+MF7Rx60buB
# DATA BYGv1qvYxlp1PTy8Doj0AbaQocNOpkCnNx7BKQsEGwHh1N29nqY3ut8oxT4z7Bnwi2vyLL6Ox7gvMn4Fh7iPpmCURRwumIKIOWUe
# DATA b6YbINtFDCzJr7ZqfpDBoi9oLzMLS6fOdBjKarsGM4Hl9hBC4jmKIdxcJeGVfwlIzAj8cXwJ4BAry4hhCi+rW0vnQZ9PaENGyejW
# DATA GQ+mugt7GTZOhAx2CNMbAQIBjRGQ2zRCckN6JVqtaMpIGC1eMoGJX8fIBDMgqQg3FrRfxPNpwAxUbxUcVdaijqsM3289RQ83CdDm
# DATA DHhjhCMBPwWIJkD210EyDoBd0r5h7hFZK5N6yTRM57MU2BdugBfB9NZuUKBV/N9VHMxh88M2ALR4MXSwnAeX8HXIqJnH2XK8wIlb
# DATA nBE6/wJYOUyonuOIZm8D5BGup8siszovIHcLSLr1RzArXiec4zBdLhpaHKyQAyyrEMevaUl4LRMYUHBMkxnHCwKccM0dBCFsiww3
# DATA BbZRbBtJE4b1cUIA2TgOMpZcmWdvzUVqddX4AJmlOY0jfGC9WOYQ8RAisyVQM2KS0BSbadlgMDVkhhw8AUxLKVieA2S5f7FMAM/0
# DATA jJcOyQbZdE5sASRIuEmkmInFjkYuIAq/8+V0KridK8x4tC34FWAS3DnAcoZtgGSBkmUZliw9i+tWh3XxAmkGOOL1SpDmubu6bPbi
# DATA mgoSGHjvPuBxl0/9dBzB1EVEgz4Ba4KyANrfv55IWTRydsW7hJuDYAoyR6YAXOlkhu38LJnAUs39yzQYZ4QRoIokg5kCZPA2MAwD
# DATA CalKGtEyBwXTy0NWr+T7VZB5TLC4gZHNr35RmKXaO/AajYiruAThj6LKaHNC3sCEwgQlAbyUsegH3pgsiI0hF0LmCj1Y/FXtPsZ6
# DATA yJrUKEXdDzvdP3lx6u8ePfP3jo+eHZwdHB+del6z4T8DTjvljqHZ2pnF5ddY2NMSq9ltqPk9uAGxN60jrwE7zkDcxwHAr8XO+jgB
# DATA 8T8ObkS8BbMZ7c+cCukpFRJ3KSx2Fk8SRMcyxI01CbLXAnoMii2xdhtyZMZ6ROLitAUF3xGvATFHT0Hu+/sBDCVNWP2NItjStNqZ
# DATA vwYibw1arckLcbZGqF/DVQMVAMTQGrHYIUqiKIEdvoT5o5KQzi+DafKzQCH8LPXXWCBCFwwZI0kZA6M5CDpU16JgRqo8fpmB7FAL
# DATA ge94KO+AoWdXxCOIAbHoUALeiOa6YBcwzhJEmDnyhakXvwGtmN5jBmLJIQIOUCE7NhDArQ2+JjB5INvGCTJ4fAWB509rw4CF0xoN
# DATA bLciDWAtBCk+hxb4y5ogIk4EXBBtUz2iLLTVOfXtiSIjjwXBwGRnwSUI5yKOIyIQUrjY7AARxWJBhJNnY+4mXY4jVlpR64mAzYcL
# DATA IFmAQmkvCXwdJ0pbgIUZ4UqQbiKkhlQO+xNbmPWBTVD34zdhDIscv4nD5UJsONzVHjI00KCQfER9YvELKvd1wEoxrtdLmScSAagk
# DATA 4yWwRc0pPIdTVGmyqZHBNtsAXVlJeK36iKhh3s/6IQpO1B1AdQGDh7RyWiq0q66BpaCszMBuGI9lHQBD13Ge0HF/4k5H2plZEyCO
# DATA EE9xcOnYQ7LHXpXhkM61Ks9mASpfsdhVZN4pYzIg1RH6nKfLyyvg/xqjIpJ5vUEG+GC6TbNRLBKblVgxpBl+wAtLMj3Kdczd0w+j
# DATA AGQ44Ho2Dm6BVezOcFLzBJfpkLTkoxTMTmAZSn2I3yyQOGi+ZDXIwgU83hT5CeEbOpokU/gGJHadkHT2RnGw0OYTqvZ6ZNjdgTW2
# DATA IbUpja9VfG8BC8SCXXAULES9oGmDfJ2jYXpLckdxHL8qxCp0YU9CXkjE3hMVJ1IWmGKrGbFIxin1Qf0adqwECUN6BYYSyqEERC0v
# DATA i68cIYZtH4zQ7rPWAeRoRlZBAMNmxDNpkqiyBSRdYJ1nxIyNfAk82K3LOpvVjHFYGDQnmblQT5M4XmQ8fjiHp3NWcFoN/5TVuD3Q
# DATA hESar1ma3Rob3w4bYoGPdjVwNng8cXg7OTF4O9qblLZBskAxdDz8aUxcG7s3u2qaTtdFLVOdBhazPV0EyLAi/0Chy7xsoZD3ITPh
# DATA hJ6BTZiESTD2MtVDhEoEa2UBbsn0EmQcqs/SIPOHaQT7KC3aLXqgTGnpjAPEPm73cIkKnJhsE0TCGKzvJZhKqLPGYgBmZLvBviDr
# DATA J5ik0M6ywHDSxE+Fragu1Pqc3ma4vofJcB4gI1tjaSic2CgNsje1yBBZ6mlZSq2QhEDpS8exUHw1qCHq5O1IoWAKiwL8QNYGuFv4
# DATA Orhkxv4i+CmgYA+YVDrVrj3WI4UXGRUABqDmntWc9vawxso7UPmU9Spmp8oM0ACLvw0QWRgXtzyQGejTLMICv0g2tFwMHGgQuq3I
# DATA oawgRJQBQfLDmDyIB6DmXW8tB8WaEA1utRQGfQNwCaHCxsCmqJkBwwFkhuolr/oazP94jIx9GgHzyGiNGTWgioKUUzhQ1qEYa7gC
# DATA 3NirJkgGtzWUwjxBZtguVYBNltVZE8Hhk3E8Zzpk+w70VOMi5Hawh8yW5b0GDGBh3sM+cXMLfe6lwBqyWcqeEGYwDiNJ3B6JpARF
# DATA 47GXNy6ncaycjqS6L2LEMGzW8VhIZ8RQmpkSc64RWGTWWoORQyu13To8USZ3wiZwyNmCPCXkG03H0CxFm05rCo5nYwFqWcxkrnac
# DATA 6raSefnNSijliYzXZ8v5DHtepCkr3PIAbVrjxkFnqPLIKcpVrhNLyQSsAkUgMtnkdkHGPemZl91NydDCrJ4jeb4JcFPU/bJ19LTA
# DATA t9QHbZT5o2RMelSWhijHI96sspr8UNydgnb2L8b5rcVe6wiEl6CNwwy302DCfhFvnExfI89eDjVqlC6gdf+VXnxxetQ9JUSH6LNf
# DATA JBPUPaJgESgviRimZMIyKYzAQgVLaXETx1NGsmfDYHnsAbuZg17eHmVYJRp3KEir+cqTOs889LrOY7UJ/GC5SAFgmR5bXsWRneE8
# DATA Hu4+SNxtmud42omZBRM9q3bD/yzIgCO91MYHGou7YP2xV9e/pFhBVKIuETGqx0plQz8CypiCx/el8oUimikkATO4Ttk8UZob09MC
# DATA yc+z/BDYfBIvlF9FjR+/QfsmQS01AE0BHRjkj15Ox8kkwT5cP7HiKUXrTkxQME9AV+f1UP4vtImMrUhmqXwn/6kFDsk+9vRKT+zL
# DATA mpKfkQQKCjr4kC2SBdgErHmbzvPzAzE9TW/ABL5k5/fckzVBP2+QcCBAO4pxX1wHY5bKmUHp8Na1/mB5vwaTElVitG3qhBbR+tl4
# DATA dYDKTAwBTFgMv7Aire1W22EE4m6MGlEgK6FCdwThDfqZJEyEfgQgGQrjKGhEQc8NLj6aTFNYliLBMPfFEOVVcC1+ygkba67uCtbD
# DATA eJnBMozZrgC4iI8rfyhFX5DTAT9MxsxvsZ3xfyIzFseQRacqTIMewFvChafoP8sbDLgdtUlHrhXkVvOEdTKRC4xhT8w/Ylh63Ygy
# DATA SNpcLbVT3AEyt2ieTNWfLDMUcrgyNiZgQ9ACDeOrYDyqy+6mn9jXkKCblr2BCEqdtjHNjaYOiLhKhuTCALTThlGGPHvBOHTmUY96
# DATA GnFkJg6Uk4k/OiGfPK/XVTJjwQNvNjD2rbAmLg3onck9TObhcoJ6P2r0TngbKQQ1dPF5xg6FEnOBeaO30vdPSUEUJ6kbxX6KnhYS
# DATA Ia2mh4RFUQVAOAbesmB+C+BtNJCDYCQM33/FQSM2vk94qz5H1OyCfFrfI4CvUX2EPg9pIx6lzrKh6ATiGKJcBs020mIeNaTRKGYP
# DATA AAx3NU3H6SWKD7AgAwoxGPxYbh/Y7v5oOQbpPSaKgcleyr6Q9mj4gNLVaimh89XBy2OLYSzmYPdDnxEYrxzuaTf9Z4CCyRBeb21t
# DATA 9XA3ecr/TS5WRRyKSGN0BzGKQgcJMCRKcTUHHRzmjUXcwOWQdY6yBogGnKpEA2G5yHoAoh8mIDnygzgY89VovusW4dCM/Spae4x2
# DATA ZqOgpM7DhEhFGHGJUCTiRdmMaivoofmtyQKQnXpZOA6SCc2EAvQLEVQkvnyTpgAIdpzttklFNiBr4PBzPEWuSgYjsHJUtW2FlnSR
# DATA Om9z4qbJnGkMdmtFkCkz09gsLJlXjk1Yu07DN/v1S5VMsscOMyN1ZGVz2SZqUiKRK5mjwLBA0fHThKNpiDjYJslyUs6ap9kMzPp0
# DATA mY0p18Wz3FTwi8R4kKZj9MJLSsy9zqyn3us4nuFqofcaNyv/zoxFK32umoQKz/TWQy+JUkiudcQlEjsdg0lzpXQL4+mbQAWTUXQP
# DATA AIK/YAgWasjRN0CP8qk9JTAuaeOAoWbiByt8XNAqVZ5q18+tl5FTIHAQSshAipqm8hnFj0GqvSSoOnhqC2A/FPiH3Tebpcjs5sYN
# DATA KEkGHF5C1XYUo/7btcnshdLkRAeWPKoSerO99wWlVHSLvNtLW9WJaIXOS+JdUS4vm14VY4g9rRCoRe2U0aoErWIJvIwkP8MIrm3P
# DATA C2qkpLI/D8V6CIi6tVyHpaRIaBYkeYl4bIAO2P2DocVrzD2JMKPA84bfagzKADNhyjJTgfeALYmZ8rmt4MbrKxVYrDzyBAn0mWQr
# DATA mAdo5Cik4mKtrdgaazCxsMZ6Js5JaaXE/IGtzbVFa/nTitE6ifGhLxDa+Byjh9GA5tMsizMVlA1MVMt6+QZkMHu7MVDOG7tu77Kc
# DATA 6NY8wANEEcqA2RIx1RU/IEhtYSDGleRbkS1Zh2W5DObRGCPoqC2jd/sKtwM6zMkRGEd5w4Mj8NM0Zz/ZeFNWplHIboJb9h5aXhVQ
# DATA 88EkSZC4WL5aHUrKFGVhZTEAy1xZWHzETqmo5h9Ywu4qyO4JhgBmiOewzsvhCW9lWOQp4kL8QI7oyY9ie46J3NkOUiP4K0dgScvR
# DATA Bu0lIBOFtGbSyslDzs48LdtdnYepg3Gs8CRRsSieYVbfdKEC166TiBN8QLuecuiGFB0nQclRTIgruz0AYEPyt6uIpXK6sHowwWgH
# DATA SgHtN6+jYYcmKYaJr9PxciJ5INkixawjfOaEB5X4tsK9U28tuLxEssU4aqIgNSiiyS8yJ3NJiWmB3FPuTValSDByFgkA4Cg6aaH/
# DATA iqQqesMYNjuiRHxTJsIuximbHBgOmpJpVbZ8FDGH/1czMh7HMFhyCp7ZeMhhbIlvopFGvquOgHJ6tiQ8AvVChOBzWJpSCei6Mkpc
# DATA uVpuMavxjNzKgMci4rsrxZcVYJvANgS6WccMN+Jmpf6q3GB5FYRpaRobcQgsRgThnh4r5+AmUQ7GCcgM0qsouHZ1m5GuytJ84VWN
# DATA x9h6WkKXtbok+QTTRGfMeeXOt+QN6xWBHy3n7NVSPXNnXgh8KZ1w5J7ok7ylKp2OuAxnfLIg/jebY+DdzNGSnrJuVveJh7MOBtIT
# DATA hDzuB0w0vI2DOTtOrSaZZ/mAlHo3Y3lDhAzGO2HCUvvYucOOBQIfhD6GVDByIMaekrsibFXam4UZiR1S3qlnlNr7vKUsk+1F4OQD
# DATA hkK0m5Uuv3r5enuMWP/R611XcUjSnUHuTlKOtIuXBrZRlk4lkYODy2ostGPsyEGSecbTpJVSohjMsjWpdKKYr6JmVHYLaYQB6n+i
# DATA +LNOJTRqcUbXmrOXR/IjrIVx6QyhsrMUywBTWpXKuSVjMFMuG3bBpmEYZKQvsdmH4WmMCaDxjr+RluQpb62Vph2Vg8wyT28Gbat5
# DATA 8nSoVLXekDWWFRt3KLYObUleB0EzxzfI6w0aBaC/eomWP20VpgzGeY0VPMaW8fe6CZLlCyq2Cvv+g1uVoGJ+5IFphb3Rcs4+Nl5p
# DATA dtFqDUZUcN+yIR+kp5w1aaGFkik4WEsQUOhuVsL2sgI91leSiSc5cbw9dQamkHGVPSu8n4lHIYqNN+S25nF+KzOnzEa1JDlZ3mJL
# DATA HrJJiwZIMvVCYJSWNxVkPuhfWrBbM8sC6vFGJdqOEg6seSs2wImj0N+YTFxQaDNKFSl/tS60jhAqV6B9Msa25dxMdGDliqWbiG6G
# DATA FMpx2Myxy1DziFfugiX5z2ZxPF9fpOv4lxOhdOqbwiadBUimbF1zcCymFAvGU0lsuCxe5vrK5phczZxxRAxdlkNitzrhmHaBODjE
# DATA QrW2eSSnCFAXJ74PRGK55SywUCNHt73tGkgkJoFT1D6F8k2DJO8EoYF36W041AHdyI0vFJiYTsRBBzVaOSjb1ggQS2JS1ly2nLAy
# DATA T02UQaEzfbwFnvmiOcNSkEmKtk8Me8ZOGsFsE1vmqcYg54IJSMO6lyKxwnOwYCMVzMmMlFIRVB34JcE55t7MGQjy0aIBDpscs/8w
# DATA YQ6VcXgPNcpkKvuKkwXVtJiV5Cdb96J0OVyMlmPOzze+eFiYdHzNWB4F15xiTxpBQMzxeS6HSGsPWqxQtpKVZITmRd1fcxDlZBJ7
# DATA i9sZ6WspZ5ABcelUGiDOcBzw5lew+66Rr6KoSznDF+cH93kStDECOvNmkk5yTT0wgpcKSl6i+A06t0k6ETHP2EMOgNNhFjn5goBh
# DATA lo1W6UrRnoNcLZbVB5njuP0WAWXeeEaWozCOlqjRMqrQw6oHYHCXU+qaZDj+AuNJqh555kkLQBojtx87m2JJ3rNO8dBcPG/tgHNX
# DATA 2Aw9IN5En1WKjL3BrPy4CUwqjbI6UkYYR+gur2MOwFU6lwxt/3V8y8hlVpeYvhVrJQRL8gyZ6pwzUzz9kJX4EFQ+mgMgch+v5GgN
# DATA HSrLVutfsQMeelu8bImpenFemEjwDWz0JbKC5ZQ4qKimzskNZlie4pB4oi3l1D1YLgw+MBNgVwzPi9NTKNQ3jMmYdqMkSDdDTPXA
# DATA g1qwegcjJ7A0LTBJ23GpmL1YWzgYB7rsvJSRHMZjE8zGrcmOsbTxMFyitZR5OqzHoi9QQ1m7UHInRrZvEbs0dOk5a4nJHZJPbMk1
# DATA raJJhtEsXizxkKvSKz22Wilpo1rqKHQhzEglhG+gxf5MEm1XaHw8b9cbrJBKDrphbNudnpxGW7XD8MDrcqGOlhkfsPamkN/ES/DE
# DATA Lgs1XOtpyiFRS7eDtxd0UJWDJajE3do7K0eRckiKtWcH45S6phOubBelR1QnHbLcODl+UZPUHRt6y+JZNfFihlrg5bpQO8zuThnW
# DATA qBlSEraKqhA5L2fokuUsAYmL0H41W0ZjYW5NRJ8YFKqqCyF5BeRoWk4e6hRFhDZfAk9p+KLARzE5JW6u4mkhQINMKh6PdEqBCvJF
# DATA yMdiTgoiOWWOx1lamhoIYLlO0jGigye3HHPKGjLrRRpidt9IxLDJKgvCeZpldkeUrHDPPmCOsHKVldZLTi87Fli6cfgUDr2sfRTq
# DATA SJ2njukD3uisskQX/Fy+7OpkWS+fOiZ2J42urD9gz8QLUQUEbeQGAQY0gRwjilhOMbhAgWh0AkoqgFhPgKt+w981cY2zmB2Wa9Zv
# DATA JlSAh57msZ1+gtQtecIF96GOuAxvVU4KnyDgI22UazeN+YDLPFbCzgSmGl45EHJyTGI3EqVRKQQcRVIBBFIdgQtw9gQf5cJcKba3
# DATA QVXmoyN2krbtVHLyEjwlSDlkw362wvkezOsiQzoohd1jr7LKzrazR3U0k91v+ET2HqnvJjLjKUaeqvO53DcHfUqwoCoCXKIiwkn7
# DATA XiFVAhPIWPCoaZfPYEVqCLuSypJEcBKBHFDngxfANiepJI6UD6JivMFCjuMgeyMXDQa5GWkeOfyrK2hEUKf8WiZfVSIx6Y2AAe+h
# DATA 0QaWE1rjbHHcqAnmMpwbNZMkR04SbwX4yCGEGdYlvioeDrKR3GiPm3lGYThVmoA8rqVZEGY0yl5a4BLS2QuV+qVKXqR4bkhxW5u4
# DATA +ZCJJIFhTgfAWQKeXkPKjBdV2YggA9EVHfOlZDNaONV37V4m4abr0CMOLDyTpByyHFUiAsaMMI5Eh0ISpTRov5JK4S0L92d+q0vM
# DATA s9XLj/0U9Ul09J/oY5RkmsyvtaAyB1UsFzCHr3TaB1hohB6gdu3az7TCb/Lt5soHWIhXehKvVBFNRjOHuFC3CNiQThYMcVjDLa4z
# DATA vIAetE3lSFhYsctkqo1WQ5nQiTk5ys/KTBiy2TT8Qzw/On9N/NKzsHFDR9Ayy8unnSoMQKBLmDD4UQ0WQBZTzqKxk4LEHy6s8kdQ
# DATA /Zdgwh84+J3OLYxrW1sByQPENUyQGzPSMICBRJTLGJuDSYLT4Qw9MSPIXT8BGsKnPHLdNGXzUPQ5wkXG441sCsKg8GTqpIoZyCk7
# DATA wAY9WHgGwbdudgPy2MyZnl9Vp0JzSwU8scY7iSvSkMcAjxIsJyJ2CQxL286pkagxUD6faSNSj5NgSvvUh2JBsUkp/9pj4VQ6Yclq
# DATA Z/6US8XKZ1iQpEVHAmhkyJHWxCHu6VRGUkpwxrKn0NZXERedNWpc20okumlsEeWxiYmiZHLCKeJsowSyzcvSbSyxujJzK2DTTqmI
# DATA oDMWJ2JYrchHRn1MZ6RQoyjUf9LwebpD3+qQ9IGyIgR8FMPJ57UVNktul4kEQ4buzK1QtX3q06pW5carKWWrBGq0syj7OlvCFruW
# DATA hJVV8Bt/AgHLqmla4nZZpcvTbD1SqUmm63QynZJlH72pUwoFIIDwLw6AAtm6tQ14M8jrZOgJMWG0LiR68gpBB0e5Fa18t5CAZO2d
# DATA NL+b6koJklRrCamag6FWso/Sk3RpDORwC6UyG7X9qcfWOpKnHWmQyYrFD6IAoN1skDmRTNlvYLIg6NyUPuNg6gPl1kyOG9P4KNYy
# DATA UH01BRVT29B+RYUS5gGMyTrpwMa4Hs2T0bha2nWaiEVIeWHueaCFgB/b5ZXsEh5qp9sxfmIhC6vOSPHoTsx+EHQ/BfBsduWwqxY6
# DATA KL6wUqJI1caMPi4DRkZyqUq3EL117ulSbRzXtFzJeYXNJz8OeQHYUK15WmnkIK14bsnpBYbFuFTvc84Agc0+SqYuCt2DKOa8KtJr
# DATA wEfc6ybHSDr3pHMsXETbGjfOSGKF3NagA5gQFSewdBLy/GKZMj7U2mv6EWkpo4WsA50gEPJ8AVZoSjh3jsw8CoWehUJrRoUJqTdo
# DATA HkmcWTPxHp6JVHRKWBsYJXPM/0gmsTYcjEATDgNdr6QXdeaTNcyasbm8PLgmVT5cSsjP9Kqxu2Fj15N8CQBnpk1cBgrdb4Yv4LPC
# DATA 7nKdLdrxZvYj4ktvL3TOSp0I1JjIgtKIUGkQegCaJs6luI9ZztrQUF/kM9NjR5LKsLAX2lr/unVEy/8L0JXIgkx13QqsHOSUK1SR
# DATA f6MBOrm4qL943laDvHMzOmaDeY2iakpg7ws+e+Wk+KvcQTtsEYRcwiF3JgoEI6d9KCDRMsDTaHaSiHVGb3caArcMOCFZ1+8optyR
# DATA p53UYYkPBCr0BDCp7PgHAtGeBZbAg0WEiLVrylDGfaBxZB0vRmWCophOGRw7zRb5M+9FN9G2TG5w9nTusGAs54TZ4uMCMNauFyYu
# DATA p8pKFsGt3YUOM13zhY/IMZILxyCZ2ESPEDFlcFDY8Vz+hpJdUSveVdJOGoji/Cy9AVrGgqFAZCq1BF6hEkma36w4F+RGOxx5qrhT
# DATA ZqmyRRtRGw11OSpa1/oB+4JlRbjwCI2ZLTlEQLqWg1R3H6BLWIqoYMhAHdHhs4MJYWx4657GsfRFU+Vqd+qvoY8NzSMTlVljzd6O
# DATA 0+hIEI/Chwm57JJdForVLRNZxY0yJhsr5nxTMAZVG8rvYkWj2Mcknl8yzdg1p4irrdqonBXNGbwqD2rqF2cnKd0cuiFEg6Cw54qs
# DATA 11pgm3FwzgempuoGmC2Dm9NwcZVLzzEQDn/fVvAQWxzRST92nFDgEawFYM0RGwLLceSRp8yoVxiqTNIlpd6zhgWq8niJcMlpuvxZ
# DATA gZXhM3sKmlhXwIQKjJd/Tknsi1y1UTmcpsV7PBphglNOSRZ7GjlOiaGUqWiYHIfT8cjcgXEU8nQqe5Xa7BQsENPPs8c3uxXrAc/T
# DATA 22As8avUSk/js0YGFu/Bg+tGr9AzxhoIuLsxpYup1U2gpXDPOh/X49Wn7E36TsEYPPi4RDcIBrUulanuWWq5NDaMOjIRijpLI2Ap
# DATA nMVSN5mCVPU4GPNGRMzMtefKLk2G45g0JDo70Wo1/Jc0dqaKnk3ZQ5jO11QSTE5BxN2kva2UB192EMYVzFZpNKd6iXoMI9GhKxY2
# DATA nuy0ZWYq45nkf5UwIGDCPrSh1uXf5NSE086UZrERLrEj5GvOzx4ImziyqkOMbeey7rhu0ofGGMfCgpWi1sC6oOhkpV79WlfyAcu3
# DATA UaDOWmtSrkF1m6Jqq48re8Wk4lGeLMjxx2d4JViVR0ndQ6+LqH8qUsxTXQkShYOoDFVONVK7vuzQacnYvJc9221KEzLFReqyjOl4
# DATA zZQdM2kOyknqyRJl6lQ2HbCi4juINHbJZdREp5I67gAKAjgyc58PIRqYLaUrIM+FPhaPVffm4wjrO2lus84VXBzD2mL4LgmuoEBU
# DATA KDwutUD5UbiSssE5I5x2N29tU4SEqyXco4bw6DLtVWSBbip1ShFzpJl1UJ1oJaLIt7TmTpHZw/RWuUA8aBqL74lD4cmCfWtyhgoD
# DATA 9akYKlzglDKBqMQDWbEUyqzqwmdT1XNB86Va6eYdHu86ngZ8+JDKlC/FY88t7MqHNWQyqb9Gq7wmqds5xwgnGrBGocszSn1wzvRe
# DATA MdvCvBRh2Eetqd9itlFOXcXCHgAznXcbs749LQDKJ7JWpofaKoIqXeCm7ZI739MVsqk2NOYuqpO70YNHcHSeeOCZkr16kNzxAC2Y
# DATA KeLvFvdlR4K30CFOdHxa6afqMNSKucIc0KOYmsRkkyyKQbpLNjJirFPJ9gilhgiKrDLfdLrDJQc2hpPM9rXoClrVDT1C3eZF3iN4
# DATA UTGsTyH9SOiEtsTYNpG0/WNS67Hq3o/zxKLK52n/i0RHdLkYqSyKIkGZ+jnS8qUyh5U07BVc11Jwk3Uu5VlhwPiQXNk5Qs99k+WO
# DATA Nk7t1IsEjy6CgOEkatZUVODSkw7MGTPxr6DuyuQwTuLr2CRF0J7DAtTzbBlwYhSryTDJaeyU6EShOnZT2zAAxcvMfM06rW6bwmSp
# DATA YRbnUtlW0EJs3nrBSKaj1hT9K+NBpA7Y+blxJqZqWUkXrZbpYjcq31bDpkSFpwMVOFdVc862jAq287SERigBn8FHaeC4qJmQxbmD
# DATA xaLMWRB3CFb3yNFN8WR9/J5U1N08WmCgNayLMU9ImKTzWzoBWlaojaNvXHIO5mZl8nBmdl3XIcny5grr0pkpMWUqArBGYAybXKqQ
# DATA 1llMOpCbErra6rAqHZkSr3mDWDw2pLIaoxdFkiFOHdqzkholwudJDGmIeqMkcpojf+QPU/cuMIAmAYQE4Cy4nVDOUWrCBTKCUzdB
# DATA SqYoH6qUqrvlxHhhKblKcfZ4+b5ZJ6urItqaTRvnKnMR5Y8r7A3lXK3TcR+bfPLMnipkFnmCe2rNYWc6kVVSaaqcx5bEcgOEWOdp
# DATA pmoD11hwYJAB4KDjf5xoOY3KhtYbVPLMM1E61HHkTPFDirmWbF8JlCBsMXkEIq5KIARqmJqnD1m6OMG69kK3deNXb2/6L4I5rFa7
# DATA 2exzts+VLm1qOff0OQkqbDZf6tidGM9W8gyZw5iGmFB9QDEmzU0XI+2ScapZS/oI8DWtGA9jN39RO9bt+KWaJpVaarUb/lHqny5B
# DATA u6CGsNbHVFms4j/naz5Ya8vVnWNnRCQVs/yqsgeprNqSKpZwqMLSGQ2gNZVNhikMURLqlHg1RFkw7VZVWgMkopDFcbUPaPW7OoyA
# DATA Hh+bxbiCPUvlAL86wJUlk+V4EUxjLpTDGXOFSlGOA0CV81DnstAnQVM3r4lYKXjebUePAAjcPaCCHXmnkOKGiFpy1Jkotzq/RlF0
# DATA 0nDBgseyH8pyI8VHH2TUeo61W+EtYC0TS9R7uYRIOR8iVzOxz0+jbZiS1pc6lyc4WNImN4USRnPcvpwjqTLG3ENbpsZOa6OBd3yl
# DATA ML8j0bEPTKXxp5hrbbTO1deofNscPcG7SUP0NFKIOgonRjiNwaoaztatvknH0+U0rOr3c5rg2JxFLRZLp+w/GlJG8vSZTLLVrPLr
# DATA NTrRQQ/5Ii8rfrOqmKYWYGoerNwpT7dz7UjpMdOHj0kbC4rUPV3IWh+CD0BG6fJdcqo00EUt9Cluub5ICrWUAsOM2K5ju/rcu0Rf
# DATA 7YPt+uINz7p4Y8UVKSqhyLqOKHI0b874UB4H7Wv4tgSpDZ18QZrpa5GWWKakECNTmpJzD4fkMZfeM7Lqhh8+Y8hmg2eKopgyuHb1
# DATA i9xNFnJkqjxHnbI/7PMbTvkPygnT5yqLBVtU4rWZqz50QUULdPEW0tDp3K+dO6X21CNQgDypgzwJVghe/tK56MpxuOFcUZ4CuUmh
# DATA g+dgyUVyViwwZdfm0pdc1mXdbCN+vMfcvcTsHGODiDL4SzUdAQV2dx4hAP0HUqUQC0fNknmij2NL+qq5pAgxi8ByVim+EOGxIbzG
# DATA ypMbWmgIoFnQNCais4F8m091yFJRGKCHy8CSbop0sYT5I3moFtMlVlPU6YKePkcg6b/K2ND54vyCe2SvHGFeDmFrsvvxwIvxp7PW
# DATA JKrXwuw3goaz54k9WT7EFVcGiUtHJeMpQD0N6FxVpnMg8J0LlxZ5GvIMDRWTKrVlyOi6te5W4uGVQfEgOZkMxPAqVSEw1Re5OTWY
# DATA XhmYFqmzLmmDWVhMoJ03t3wfHzyJ1F13oyUWa/Lyd8k9vBewJzm2UdfFVN7cVjJx3bkJhG643qDMTiOyIkFKzWK8UO/qDeVhMurL
# DATA IS2tUvD1TBCxl+Kfs3NuqSaUZG979pkPq1Q7CFT7DUs9zSnpeEpdEuLTkpwp0kflbjol/WlS6qJJInHQmR3yRPbXbejDAUxSX8nx
# DATA AGR6X+yf7PsHp/7Rsf/V7snJ7tHZ1/7z4xMfHvgvT44/P9l9UffPjun7/k/O9o/O/Jf7Jy8Ozs72n/mffe3tvnx5eLC3+9nhvn+4
# DATA +xXeC/WTvf2XZ/5XX+wf+cfY/VcHp/v+6dkuvnBw5H91cnB2cPQ5dbh3/PLrk4PPvzjzvjg+fLZ/QtdvPYHR6UX/5e7J2cH+KcLx
# DATA 5cGzfRsmf233FMBe8786OPvi+NWZBt47fg6dfO3/+ODoWd3fP6CO9n/y8mT/9BQAgL4PXgDE+/Dw4Gjv8NUzgKXufwY9HB2f+YcH
# DATA MDNodnZcR9Sotqp3BAb6f7F/svcFfN397ODwAPCFd4Y9Pzg7giEId7sM+d6rw90T7+Wrk5fHp/soTBGF0Akg/OTg9Mc+zEAQ+6ev
# DATA dnVHgF3o48Xu0d4+jmXN2YNlwun6Xx+/QmkB8z585iAFEbXvP9t/vr93dvDlfh1bwjCnr17sC75Pz6BTb/fw0D/a3wN4d0++9k/3
# DATA T7482CM8nOy/3D04QSztHZ+cYC/HR0hCvQYfPdABtUOV747s4gipZ/9LpI1XR4eIhZP9P30F80QK8V0Kwb53Pz/ZJyRb9OB9dQBA
# DATA 4cppovCZKOr0CjwwRPE1kNex/+L42cFzXBIhmr3joy/3vz71bIwAjg257n52jEj5DAA5IHgAAsQQrtmz3Re7n++fWlSBY3py6XHd
# DATA P325v3eAH+A50CIs/iGj6egU5orLCj9IJ/4urC/2gITJa+i9gk2AxHekiAbGxt9sYKtm7CJB+ofHp0h93rPds12fIIa/n+1j65P9
# DATA I0AU7a/dvb1XJ7DXsAW+AdCcvoLdd3DEq4Hzpe19cPLMUxuMaPb57sHhq5M80eHIx4BC7JKIz1oJbnFaq3u4+P7Bcxhq7wtZNt/Z
# DATA xl/7X8BSfLYPzXaffXlAW1HGASAPBCcwO+pB8IiU12+wAYmXf2jqOy0cUTJSK3JYnT4Jhc3GDgmbIxu6cAvnaYsTYhiL9jNOsaAF
# DATA H17iqsqSGy+clw/IcYK5h8phfMNW0JLMPTJuWDuWnoIbdXgI65SOUz7zi4eb3tBtEJmHftNhlo6xSgIVjWblA1Xu5DoZW7CX+OUc
# DATA s1clIztnwsxhFBcR5lh7litEplMisKoDiHm3sC2QHy1n6Q2KX/C1VLuEAc78O1OnDr5GKXYE6qj0n+nwo1xNJDdHzuw7GLiSNt04
# DATA JeE1AfKSDq1mIIpTCd4ts9wh4bqE1bIFF5PCDM8rCsfoTGEJqSYLz72SlpWcWN1LzhdjWNcuW7dP6+BkZs4inEkqYR0z7gPxJRu9
# DATA VJ2K03q9Sh09IJMoC0Y4MYRXvz3RF4su5AgOZZxZpy/40hmMV6oa7ONbj5QpcYZbxR/desvUE3WRXZEziJRqVUSPbJy10FxdOWYj
# DATA Fq88nKXk22AnlSp4NFrqorY4mxFqm4CTHyIi6V1VLs+aeyWjk2TS7XCexCMMvAW6dpTEVho/yl00/0Ms7vcj3/8hvZ6qU5g/QhMv
# DATA yVT3BIe9wNv6lmlnWZOF79zK7CWL8uDzYzTdIHu8Il5XJknB4Df5NnOv6h4VrhUtlEZx3mZ6+qatKwxEqUNayuyE7QMrx+a6UrSQ
# DATA /ytl66l9PzH3o5zkht2MvLy+BLhcpS75Rl06jePHGT9yhz3dm46mrsoKtClXp7e7iZYP9u059d8MFtmYA4rGrJjY/+HVYjHLtp88
# DATA ubm5aVxOl410fvlEZQI9+REd4cvIEHAq0GCtF+aOFCTha8mpYD+6hOfpFEt64QUnwQyTmmBuOj/DqscYBuaiRYaUbzu+x03p6Tsd
# DATA bw2iuJS3e918slDSkWWILh3Dt3pzdqaqeF/uBZ/blAd9xEMV6mAqxztmzL1O7KpWFYoDf01d5UUuMz4nFwdRpmHgGCMw8evY01Gw
# DATA SCeI8xU8XFD+NrO84VLeUwrM0U1P2pQjyUsKhtoJw3ixkKwnc15XXcD0lGhAHz/YUIalDrDmi8x9nUM6opEwFQPi0lvMLBFPtrkp
# DATA Qd3vF89rlFWHth9sTb5+jSKQWA2Kq6Epbmh0oTWTTmFd7W7dCPJc5za49IlE71wvyZoM/iAWp95HdAM0YMJ7cDd87w///if5BzbI
# DATA wd5+YxL9Hsdowr9ep0N/4V/+b6uz0VKf5fd+u9P/nt/8LhCwROUKhvx3uv7f93cXzuXp+iiW553Ek2mAsSA5oc1HnbmIKLtDx+li
# DATA AbwXs7mn8VjOgUUopynbjXzg1MsNaZfTSGpcES9Z32g01zGM+dScdVFaMl+aSyUnWIWRKzvkZssGBS5+Mmdx9VpXzkJRtZxJqtoL
# DATA GKLdaGpvn5xSw/75fRgbVVNQBhd0GZDpI72ZgmW+t3+EispnoLBhDnY6Dk/O9pT6TShRZe7DW1OSTwHNQTSA2eS0fHX2/OXhUwmC
# DATA UFYkSH5A3JOpugPzci6u5DNMQlnnJBQ9CpptdJOEupqK7vJBTKtFA9nzSs2fAd32FbO+BM1hOWwAEp/M1Zo8GQbha+i8fn8rWEhM
# DATA 6H2o2ZQKi5Y0+cnZ4ekTXK51RIfEYvB8D92KSc5dLMHPZCOHbu4dyX53nd6tbjaajWZNoVoRWAPsq8zQFy3q3r5VfsEhOaaBGE2X
# DATA fyf7H++lxASqRvjT7N+G/7eb3X7f5f+tZrvd/QP//y7+PfnYP1lSSUBV3BysSk6hINYE9h7Vkj3mCyh1/Y+rAEzcDIv+ou8qxONd
# DATA dMAAWOvHT7wK+mX4XFblKSUkL/xR5u8oPblaQVaxPcoqNfU4nN/OQPvMN+GfTbO3/st5kk2CvTHXZ+Fv/p394hMwlZ+AGkv8aABW
# DATA PRbOe/LHM2r6JKQ3TY/REN6tVmv+zo/8t54P/zC5lz/hP24lN6RD0yOK3FV54E8b3KuEnT9tcO+fNsC8SRbVSqNSO29e+J9+6jdr
# DATA /o92/L7/qdU1/guiYAaWxza5waqPnIO8tD67rNQaDMnLy1rV7VmAF9fh6QLT1rYpRRhsgkY8vW6gh/mz3dP9wauTQyyO8Wbbb9fv
# DATA 6eMMLI10uXiBl/Zl236rOYDtCoYGiMfcow1+5PR1V4fVA7MmngQ8Wxi1ugqcWiOL0ep7GaAB1gADqlrhdys1RGeF3X0V/65mRrnz
# DATA t4n9003sT/XP4tCckhvSEE9V1rTGLe/Azl6AkmGQiGb1Db22P5+n82rlmTBLOZU3ViVysRoDXstIW+fWt+dRUb17d7Uq0hwVSN67
# DATA isPX1KnkK2c8hP/2znvyhJUTJbI4AB75p396aCrzgXFPBSYCziWloyCU48yVcnRtE+hMhVhZbYGX0jnoT8dUcI8cmGDOYy3jBC/C
# DATA odLOvLdJIJr68k+xLzwdE+H9tb5cqeVPElFZONOK06DBLperbXShlIbsNjPMC/UmbipGeqXdbPeaW61Wu7kB5DOI58EgGKNdP9A5
# DATA lQMqJV/ZttZJYCGkZsvJtl9pbTU3omC42Q5GG6N2q9feaDc7G5vdfrO/0W22N3ujfr/V2gw3e+Fwc7gRbbbiZtje6gZbURA3+8OK
# DATA oSl1clb1DsR97pB1pRNG/fYoGsX9KO424fWgG23FvTAMWu3NdrjZ7m2OwqA3DPpb/c5m2BwCRN2NZrzV3wijbtSvuNukEo6Cbrcf
# DATA 9obDrVHciUbh1lY7Cjai/mar1Rq1+kFrK+q1otEGTqY92tzY6PbbMJvNUTtoB0HX6u+CP97VvTvF7jK+tX0HjyYsY2R6f3J6fNTI
# DATA iD0A9Vbp97pfHdT9a2KKi9tZjGUz/J2dHb8yRLJcVICPXTcWKXMVYJ7b0FgNgfRjD8A8vBGS9/4LeAhb+Spod3vAvLjea5Wh4rFr
# DATA tUaUXMYZ7Pir+A1uIFWeWd27F0eHMWiBmYJ1FixwwPOLugqgA0Xd1YREkpHPDf0/+iM9GYYNJ8TVdCv48KPdOeiojSSjvwINPZAO
# DATA qKTFNMQegBfIs8+W6C+Ct/iDmoRDoAjUeQ7RCHXtAkC9IpQIHDXDt9CjU2WUYvFSTAumNg0sya2HKcXJOTQBbJw3Gg0cpu7zdwZE
# DATA M7x4nMWPAo7H4teEm/JrT707a3XGoBoorBncOyj/CFHOw1T8n//c/4h+blCEI/sKVP1q5Q1s+9Z2BaYmQ1ETHpyxMbzF8jk7vmAe
# DATA zYWq9IOGULUHZkAFGXWvo/Bp0LiTo8dJEGp6rDvicffly8Hp/t7J/pmmUwJuHbrBCaxftyqaVp1xwmSGjv3cUM9i/j25rlaCOFuH
# DATA Edcvw0mFVqfOs2qAZRMQ9YFgbbVrqlt6EWTiYheslrPgsppr3WrX/fZmzV0jwQ+mfwWL6rl0IlPJdYAv19U4VKyoWruomS1eWS5G
# DATA m4jNOy/IbqehrpnuZ9Ngll2li6pilWrxGRe0s3G1wHLDiM6w8YO/WMbz25Pg5tUUw17VtdP9w/29M245oKDO85PjF7ancsCyvyGd
# DATA fUVZLdyen+wohWDNWQgukrhDQvwUdAh+vzEJZtUF8baGGVQhz9p2M7zLHGj3/LwSRJNkCktFFDDgb7jDKtooHcDqYA5dpluVPLq4
# DATA sBkDbg8CsQHbrIqjgbZIXCX3a+uiVrP0EaM/VCsA6WgslxhjDDu8FZQb1cPgAx0GRt7iP3Kzg0yrJBHCDQs5XwyWS/6GDxES/LyY
# DATA pz8NpgNVUhl/usbQs24MH/XDCyODCFU4QFmn6oUBshn8YZ6OY/ttnF1yOYBtSeXiQHFc4hnlImblCc/YJgFLItg/J9MhRuJgK9n0
# DATA USSB8zCYYpyG7ghJ4nGUXVicOMZzzcB0Ca8Oz+e3ZUF2fN0LCx2mHxCiNjmBEOWvFf8T88LTXJdKfhsK0U1BM7YG2raaMBz4XCBi
# DATA dD11KPEj6homQd9yEBOdVFYRISXGYe1EbvVUZw4/FfIz8JvTMfewhIqwhBAvapzezxO4TSlT+EGLshXMHt/5Qds/PsHslc8wTBkh
# DATA nxvM0ozS94ggmYvU+Z1aHvlqrB2tF37aMBRy8akGBkQbUwt+0lMmxhOSTtSwplYDhovXhvGjj2CrEIuOBsECYWLpQd8uGqpIQTWs
# DATA 1dzlk6EbmM4vPZmB6ccAfwzskWltoaeH1lUrGYIBtC8cKi1gKolwfd3xizMX2kLOgMTJn3AfwJ98jxkFTWPsF/UatWXPsV4hfJfp
# DATA X9Qu8i/CxO6VP/9BiO0Hb9UQZp0qa5VPwk/gv7XGT1PQbir1Su2OSXHtB2+JSO7W/kNh9mJCIdNRbOOz24PI4kI5NoPIB7aCoNZy
# DATA HoKSzZjjipX8K3pHuwot9N7gVz9tCP+D0VALM0/0gwZYfZegBK6gDBmbqvlMU8VOM1t/LZmmNJOp5ocsm4aeijQCgX2JIFv8mzic
# DATA 9fhBasYg75Ij1LEGCV4sA57Gt8YKosgZq/jGnbf6m4UK2UioXZTJVkea1qwNTila6U0N/3POP6Gezsq39VsOMqbIc9HmsF0SXRgN
# DATA v0j51NVFLdeNoeWyrkQqokK+ryRjoePzsMTH5NJ3ieKEShGDRE1QeqEvDV0+eQtIIHcGcSZyl7fMDAfHHSqcpK6dnDzpbWvydy7r
# DATA LRUGNUeNIBWfbYUyBUL1YL3f4OFrZfxAVhOtOjKpuOOy/SPERnlryH/0etgip3zbiedzHD1nSWaEng0lIwVmjsAgAi6ert7EujNt
# DATA 3OG53PIXpEEOUaYHlinVczZwyf67IIeFsTQtatXQwX/wjYuynVvyG208xt7DHFFkJAZVNMrzkhI+V7b5J+lWBItfyW+2uxzF3pUb
# DATA 4Dl7DEO0VdsAVzZtML+8Pm/z/gFoYzAbLq8WlaLWOrFdcw/qaLo1SXSwIcVThvtmSplwAyz5wZWsBhhwhO8iQgfs0B6YEdcqRWFq
# DATA XJPo5CmVnwleRYjlqXRHZdsGWzVcQGpGVfWKxM86CvXecOf5tND5R0/+/DxY/9nu+p8117cGF5/84EkDk1XJwGMpS91YSFlFSXh4
# DATA ETOsFpZ/NS+bzIgjGO7iba9zpwakYdQq1FYPwje2GA9uaByoQJ0EdhlOxNtmQhQSlDCof6LeR1o3vzeyvxhXynpU/pxR1ojfwGJn
# DATA p0DQ7IICHg+/Ytme56BtWL/nDRjL5hpBV9TlpwX3BfRENc2rT76ZfzN9cgmb7psCahXLFIev6g1AOacPdRgC/2d1Jl3NsbMLFnVc
# DATA AuuR/k9pnfN84izPL0rWXcNmzIH8oq+SBFiJZ2pENQiS45tptcwtX2cSgGmXPT3Hhxely6DB5LGQ8ksApoeNnO+e9wk/KnjeP2Sy
# DATA bvzGpvvllMGyb4zQJGpI3/+ktE/y0D/1ER9oDDk7xoEKSf+pDpO4DasaHeetC5xxhVRpUU8LYqCoRpJCpxelMVsCTZXs17sSjYfZ
# DATA ufbZ5WxIq1Ml7JT0yBZRulw0sDA+8P4vkXfQ4WqLOxdZScYTtro1wg4x5G6+8qF01E2LLLrXK47My+LKXins1HQdWVc6mgQi8ljK
# DATA AfvQeBwILJGsug7rDoddZsE8i6t5DtdELxnxKws5OZC0s/Uh9L3Uagk5Z+pyoSe5nDBNHAOIfFU02ZKUGqO0bp0MUJg6762cKNFX
# DATA 2bGfmBWRBoVVqzHFN1HXJFSk47hBP8kDK7JiBUc/9c3qE0lJqJWpit5sTDDD9TJGp8GKthKW1RFV49evWyTLNHqrjg1rn6q4jLFE
# DATA i5XmgNVosCxNA51dOmjwJlnsYSrXjt96CtpkQ4r+S3YB6lCYscvx9Cou7r99/k+MCckYOx6Mg1skm9ntd5v/02l3W91c/k+71dz4
# DATA Q/7Pd5L/+dGTZTZ/MkymT+LptT+7XVyl0w1vbW3tBd9I53M5WkMnfBI/swwaUgjVQREyanDfPEvD11g7CfZkA7rzVBnR+SUxPfUd
# DATA k9nV59F0grxCff1phrdo8+c045ImONY4GaqipC/hq2oy131mt5n6iJUX1Gd0LnoePKSYKGgTwA8XyGyBC1axp+pggDxwMEA9ka7W
# DATA BvYF0KJmVtPD4J0fE6mwYuchGiPG13ObTALMmqTE1SweIHPyPC+KsY7ubBZHKoINVi3mUt3UtpXVlmSKJao2AKU8tqxABB3fA3bI
# DATA gV8Q21X8EXqs1bYvsCsV7PbV73S1qBV3xbXTL5HODqKL2Dy1Wg3SGHhmEaZzmRvqQ9bU+Ip0tNMSielerO4ZK1IVe34Lsmvbv6d7
# DATA 8rI4YzTwW1atObYzT4sXQq0N0kRWZY9kYUF0EAnJtRHF8Qw/SOuajhmpO9ASZZ5L4hL/jIHBtyAVaHQAyUxPGpxXYA8SCVbQESXz
# DATA LHloTxvQZ55QAREBghbw/MKxlq/RtRVbrRhA/hnhO7+wwCpZHWooy0Oikn/hbjDSD5TDaSLTqLJdUFq59XmFs5HsWeafWFN0ZkC6
# DATA OcBfFSc4RVuzGETzIqvkYP++fyq4oBvsscqXnDnkZIuMCwJjRhExluypZFZHcTgO5lYZh2E8Tm8aBVeuygpxsMlekAIi7yd1wmVF
# DATA ryE92i61QHibV/JU4vycR96Iykuny9ljMOdMzCJj6mAVBf9rzO7bzswQtb3pDE2XQ/wQYVeiGJeUAbaIPMIc9fkgnS2kb3ciio7t
# DATA ZhfnqrMSgl/RMD9Rx+snrAv0bhBNoLSqeSXkpRWxU4XOSAZjZ5UZLff6Ouij/OEvlkkMBpFkqtYUK6YMvigrMvULGwwUzY1xGkTI
# DATA MUtGA7zi0QQY6WPoDIQnA6y3YVRlr63kE5NdwrmCGNTCvblzlE5jmdZIiuFTSzkRL68ZOMcBbFKevjzk9dojYhcyoF8OqWWFxODb
# DATA O5sgXBD4OAw15hdhqg2eZEOkRkOaMtdzX9/OO5XIy2isNWQ46NB83AgNPCkIetUgSua4gJVaMYrif/zIviR+yMFD6kwlLNfL+z2f
# DATA YNFj7pcPbPJrcjR3ScXO85h/gb+LULm4sPEcTCW7Tmkl7NNbpZbwU9FLHPZESMztQCHRs7kgW74/B6tNyXw0pQdKKldRK6vrW005
# DATA kXmntdmUfiMwzemg0A7X8ZqksEdQ9a0iTNKeWt5c0Zn8fKMf6i4s7uPsVIZg1R6FTUTAuXuViIpqhqJe8qEbktgfwJBXEuBn1CCl
# DATA Y6Jq/M7j87GZ8bgaCiVgpQF7Z50sp1PyYLEVvaLVF3EwXlzZv2CTJe5IFE9HdLlP5Ypa3cqKh0RfAlXpesvDPJl9CyAoJWGqxn9o
# DATA +OE8Dl6bnHFc/GwMCmK1LYw7wLKwXyLFirtkb/fo+Ohgb/dwcLj79fGrs8HR8dngZH/32dcVxSjlwPNgOcWiWdV5mi7q5vibzTct
# DATA Fkl2GCojYHvIS43LcTqs6hdxD61/XKm5YpDvgmpgDQeyv6rwJc7CYBabN5HU55X1b6K3rc4d/Pmkwmm3DfYRy+iNJBtktxM8yl2t
# DATA 8QWcC/0AGBf/eI8UqD3ANAUveNoDZuc/wTTP8PVylj0BKsBrTtbZi1GBRxq8/Nti0jUmrxGkSRrFO820jycZ+EG2g7wDBRKYN4P0
# DATA NX2tOYQlHXG0Iq8HGSBVO+RkFDWqql9UdGQdHVlomDbwPx2wN6/iN+fbm1b4muYBcFmv58lEFDqhEyoAYmPVlqVgiu8KfOwHl4Qw
# DATA VWeabl6hm2NMoWSqiQLG3rWlSJNNT/SNC8HrYaxmSbRTZLfDMGm5xD+T/pk/yFfRmoh5nU8VgOJKR5LwNTwVs+J1S3Mp7LyDoy93
# DATA Dw+eDfaOX7w8Pto/OpPRLO/GDvkUqgQvcFC6yRk0rMqFhss0LiV39zER/X0gvTo63X2+P3i2//Lw+OsXK0Cy+syhGGuVRgGHzyiu
# DATA XcYJbJBgZQkmlAAl9kXVZQQV0Ry+aczVYWDkAZt3Z/Df3t2fISf4poHCx+EHZYaLYhGS9uVX9oIoukUVpDGka/7W6f7O9evZtFLW
# DATA gb5kssBnuIIG/4r9VWsXtjZrcFRQanFfeJawoF5w6WEfwtbPkp/F/o/8Tf9jv9Vsd9QfG8Om83tX+XD/8929r4Hujp4ffD44Oz4G
# DATA 1n/y+X5FbRS1UzHWbJR63gX6WZIRwCyzze+i5FzinR9zTo8j6r3QggFoGG96NgRRVdyTXwPyrjXmJCoqH/Nq5kQE9+CgPSeEVxH2
# DATA yf7nB6dnJ19ba2pgbaApBKqK+NRIganyWDVuH/D5ZsxbUYqP7UYyXbn2KzotyVIQLxGF5tgXY3GMFya4zrZAblKOqkldWhwsi5+L
# DATA +lxq6jPglC7GvkV63+UosAJ8WsLsap7i9/09HsLcSZVMBRU6ULNI04a/y4w74lpOWCkmW0hJk2AqfSnvUN1Hrwyr63XJrOYLvNAH
# DATA wNVPrSueskWKhqr2bXgmH9tSXW3XJnPNGqmuAiYy6Y8piVWZYfBsmq5TQZgZXpkb698AznVCxFJl466vc7YvfmayJCB0tau84mu8
# DATA cZbDR9pEy8ksq+pXQbxPsQzOIMjCJNkh64BfZQ/UQNlnb2n15FQLbAXrK+4HVcatKh5Ti28/sdynZTmRxnuUE44Oad0VgFJJA85Q
# DATA xFZdB5lmsCQxL5PpGzL8KrVaicpounc2vstXVzPhgifoUay0uG2KfOT0+NXJ3v4q1ml4il7vT3YoVAt6lWhOQTRYxG8WVXicoj6z
# DATA g8HV9U3pYYYXpM8p1el8kb6OpWwsfSIOg1G8CK2eeaVSOf/zb7K1ytu7p/WLT+Br3RqYXbEfk8OIX4d+Kp/mvp+b78ygaTvS6PfZ
# DATA 2CvcH4+2vxE2q/8z9NTWxU1reWwdkACR57bnK8sDZbm79b661+Ptle2CR7ikfycv9IXoU4IAsTpWOTx57gVyRqJf4bYsGClmv+LJ
# DATA 8iJDqOWUOGsY9doO78x0rsuNsK9DTJesZOPkvB4Fz8cj1EXrsdrBGlKlhLMUukc/u8+6042clVjRmdEWZWiz1e4ZHtU4iSM25G+I
# DATA oskcFcXdXlPzxi+CXOICK5N+SkilqiGELdF4ojkO/6IdV7UPV0d5lcWqspj1XOwgMXorlk/Aomf9tnx4Qm+6XH1eZr5U5Xdl1lrs
# DATA fm7bM4/V/T7b3fvxq5eDl7tnX1RqOfBKrO8V9ra0D6+gbZWaimqozWw9z2qFrdl1VgVKjWvn5QIUIhoTPrJ4/rZCJ9W27YVVyXvb
# DATA KhTcoKAx/8pLnnehVnAA1YsRivir/0c+DNzv363YieJ2l5E4p0fNHBR40MESrByqbLC3loK5TTRo+A8qZuzy3eYZ3tWE3V+z2XCh
# DATA yl+4vJG3cUyX3gFsP0tmVQNfnbtaoQDkKWwlxvyPdniEc4Xei8coB6IVYPXJz/efDZ69Ojk4+nywe7L3xcGXeRWhxI9ie4ncxoQT
# DATA ZZ4YLsUefv8z4Cj7qrRBEVnMrLA8J7A46qlWKlBo7JLNdq9uRVZ6Gfxqbi5PJZwxU8GMpWrl3f/7/q/e/d37v3z/N+9+6b/753e/
# DATA effbd7969yv++Ov3/xG+/Nf3f/3+L6HN/8YPfvvul/D1l+9+DX9/gX/f/w0nYCF5KY+UE6VS9Rolwj6Og+lyNjDGWt6h6QR7CnkV
# DATA 6NfJfJ3lgdYh82nSmzNDua766zqLHP5ICcwFGxgZiPLLNSxzYxVBf3sLuKBYu13xvEqNY5Yo9uxRS3v78cds51rOte0y79hdznom
# DATA XNJqGCXt4l6fBA8dx9OCTc51h5U545oRloWznJIehzn4bHZb7mnKPWTPm5kInnAplXOlypdmf/6Oyesp8eblTW7l3NOvk0IaTx/n
# DATA kH7IA1uzUj3iKXkF9EjKmTtFU3cMdlJ+d5ikoAddot/K+7nagyuOoxV7xQkr2BuGKWHHL3PreEWKMEtdc5baV0RVQjj3zVPPjwIr
# DATA B0enZ7uHh/vPBDgKqy/wBqz7nL11NWUNzcO7AmYFnaPyzt1vf3sq+YD4TzEjDHq14BGTATFLU0Lv2DgqdV1/myAQ9kXix8z2+/7+
# DATA GzxdmSyoutF8GoyfSDVEo4xwXg1djpOM+VIXlrnfHmllCMABZLo6/sSrU8AANjO6WRRfK5S5vz7CmW8CfJbqmzjpD0SFdvaD0KDK
# DATA J7hg1iigOjqC1Qs/drBxvxua443PDvDqj+OTr2FzDF6d7hsIy8aju8U1yh4MaJjJn6GfhjehHlE5XSTDAmRXaAVYLV83Hrt7XAJH
# DATA 7XHJGXkEs5gb3qo8AHT1/e5DSmfAoHxrYjLonU2VCgV4C2k8rcpX4oD43QBGY6JZW9yilfPd9T8L1n+GJ8DMx0Fj/eJts95q9+8q
# DATA dcl3m2unjVKQrAEeIzRenhz/CSwhUAzeA2NWkvLtd/wSNzA/ptBOeYKCZD383nzFTk4T6io2Tn/I6gvDV+a0eiBqx1odXsqiUcP3
# DATA 7KjdxEHUnVx+KY9Xt6UQN5eSD1baJzO6VQ3PXVfxBYd95sISUFYzZa4rygRWVxHdLt8FntW+fYn3OlA/K0Y4b2pbFJM8cEDH6Vxn
# DATA WjdIVqm3pLk8lDFyIZoDxxzyfbsd05rajiHuRHY0+UaKGQIV9g9QegA5BtysiNWuAn7/gWyBWomZLpBYapNEOpWxbu2TVW+q1XNf
# DATA 5G/3v4nFAY1XAK0qcQhgkjfW80nluxAXFt+RxdhWGEVnB68ItaVP4jRQp2m4yIVXHtPIk1DRBhPg7U3CspE9pZ6JHstw58qvhkcH
# DATA A/RFDhYpZ7sj7VZzPv9a/T6ni4q2PYtHAd27Bjb7GK8R0MUM8Ze5Ko2KRwnNsQd2iNB1KI1CQEVNbBovF/NgPFATVP1lPMtz0j9n
# DATA 4o5ciTc7wPj7xMQqWiIXT44GNRw1KwA9vx1ojm9RhcLKI+LO278nk1vSDf2iNa2bTAFNA9Wu5HyGzYWVZDGvfLRTFiDIoaV8zcj+
# DATA pkUzAUPllLOc91IGSKx24/YQRRnWWVk1FheQY4LrxrgpOvlyAhk3OktUSW7ELxtNzB20JKiNhpza6KJAHrqeNwWstcNB/ZY2+UcK
# DATA F05wwxYNmha3Cx4/X1ljEiMtdVOWA66dhsspU59RCJx9cq/IrbMiYFPZzaBMaRKpWyusinrhQVVJMrpdvwvx7LwTo9DxcqY1KzDR
# DATA Mv1luEzGEX+bLTkrlSo+6waUqYuUISM5o4sUeezokVbjwhiUO6b3D4brYxnV9eeaTFk399dAUfpaMfTK/RQJRSpFVHXrc2VFXJRa
# DATA EOf3WQ8XXjF7Sg6v7lh6EJ/BLztlInk+K4HZn14zJBhcBc4l7dUo9za3UXJeOcD64OyjM2/Lj+UHWEq9+HSB4cmAbl48OPtaefRL
# DATA MsGATwwkOOxrwKuS3XOE0RqQdPL1WYy3GkuKjySr2/xiRZzcipFzHJnHKwEGyed3BeahqP3joWGHjwboox0bvscuxrPjvR/DSnx5
# DATA fPjqxf5jFkQp48bGxoPfp4qUy8e1bAyZPZkeNmFFFffsmpKYdft0kiNdlcFRKgVE9VC9eO4yfpjk1/4c7ss+r6BVm+IdFdmTSomE
# DATA eSDekdCJ88VtCekBzDI3klImyVi9UzXzqpUFNcrFme64buGlfNk1CB8xDOVrnVNcVFxDv12aLrpC8lIQDjSi7QcmsRp+tx3DVPcL
# DATA 0tdpJmfjlYx2ZPr9IUFKu7nOS2BH+8oLxlKt4MPVMo5jU/2B7fvqrfn3qi9ly65fvkdvcgYpX0Zbiav7VTRS6liSJa45Kl35pn5A
# DATA E+M+rS4LL7taKVpNJQn+Sku9P9Fft1qhvv4uzCtHrS4PK1jJTgqBu+u2fw+Kr9o8lh/jMXpnUedUWuQHanofrHN+d/pm2QmzQkMT
# DATA mzfqaT6oVB4F0YxInUnyHhU1shtLtER68jy8aXBA8mMwIDVjMEA5PhjIMW6q2jCnQy1cwaGxO79cYijnJT2pRrEWYTuDAfCSwaBm
# DATA vYlBz0Egr1QBkQgeFtoFxWbnJbFruf0ksjxqK961z5CEVykieef8McdDLu7vljMV1k1+VUA19XYqVPBpgMUKlXt3ToWjpSP6g12p
# DATA JEeHwxNDucwaKhFCus/RaDFLgl7iVeT3dSDOWy0LdakCE09+RD92gsj/8+7v3v39u9+8/9/f/erdf8O8kL/DjJF3//3db979V078
# DATA kLKZxeMxIgyrRqGs+8en8uHH8S19KnjWT29hwpP9N3gA9d3/9+63MPZfvv/bd/8oMPwDDP5r+PtL//1/hI//jSD5Bx/zUfx3/wS/
# DATA /AMmqLz/PyhF5TcN/93//f4vsQX9+p8Bdmj2W/iJeoKvv37/Nziv/5+yXH6NM3vqv/vV+1/gwO/++/v//O6f3v819PUvlCGjhnz/
# DATA NzIgps78J+rrV/Dpr9//n+//6v0v3v9tA+jif8L6L1fxeEYif7rA62VJQ/yO73/sbbR7ufo/rX6n9Yf6P9/FPyxQtkaebEnHW9v2
# DATA 10bNTrTZDvr9zkZ/sxeP8HabUbjZHrY7W/2wtdnptDut5mgYNpubvX5/2I42esFw2Oz3g2Y7juI1zH9cI6fxmrqoZ03uU1wzN/es
# DATA UTVF+GFjY7O/qXIm1wwcnf5Wqz+KgBqCYRQ0w2jU24iGcXOrH/RG7Ra8tRV2uxtb3WjU7Hf6w42434xbvXgYbPRGQdRdU7ffUL/6
# DATA qtMyEPpbGyUA9OK4FWwEQRwOo81hf7gZRJv9OBr22u2tsNXrDltR1AlarV6r1cJSVkHU7mwEnVHYDHub0WbkAmDftVcGw2a33y0B
# DATA Iu4P+51O0IZRNvvDrXjUDXq9cCtoxxudECYcddrdjeFoOIqCcHNrsxkFW+HmxtZW0BludFpbwxwQJQW/yoBpweq3ylASbXabrbjX
# DATA Ho5gUTb6nWEv6sW9jW5nozPCS5aiZjBqtgFnG1stQER7BLiKo1ZrY6Mfj8LQhYbZz2BIV2yugqTVLaWOrQ2gjK3mRieOeu2g2x32
# DATA kWxbG4Cmdi9ohe3NjVG/3dsc9npBtNGNATOddq8TbfX7ra0w2nAhoXvuBiKEV0DS2eqWoaTZbW3A7NvN9mawtRkGG2Er6MWdXqvX
# DATA hyXpjuKtrU4P8AP7B0ANO/GwGYW9eKvZgeUCuioBJFsBwVavlESiMG6Gw/ZWdxSOgnBjM+iGsDOBFvqbw2az3xu2WvFwFHZ77ajZ
# DATA DDabm0CqIWzX4bDf3+qGuY0CqjKAQMdFy6GAHdftlIARbDTDfjfodACObrM97MftYdTejPpBFIw2giE829hqbrVbYb/VB8R021EU
# DATA xb1WP+4DavsFMOY/GwbTVVTRaXXaJTC0o+5oYzgcBr1uD/jTFmB/1O7026MQOFanM9rshnE/6Df7W1uj0Wi4FWy1t/qbnc0NWLFm
# DATA u9d2YaDb90ag5dyAHb0CkvZWr7dVAskQmFrc3Bg1R+Ew7AEfGQGzgF3RD1r9qLXZBbB6zc1+GLb6zW531NnobXX6QTwCym11O2FQ
# DATA AkkGVteqNem0NsuIM4Yl7o56W8ONKOoD0rf6wCVHnX63G8L2aQ37va1RK2gBB2l1kbXGo81mM9yMO7iYUdBZAcUgBGY2Ti9XQAOU
# DATA tlVKqa3ecLQ16nbjZhDFQ8B7f3NzCHwz2gibQW/Y2Ypb3S7wkGHUBFLdikG+dJq9oDsctsIgbjVdcEjhH0hSZrK4XbVvO90yBhJt
# DATA RS1gDGEL/gf7swNbsxN3O8Eo7nVhSeJWBLx1tNXqxv0ojKJ2azPe6jRbmxv9diveinKwKNN4xcbd6m2USRggAOCL7a3WMBjBOoTd
# DATA YBQhOwEC3ewBrTSHrc3N7rCz2QMa6rU3W6Ngo7/R646iZrvdaueIhKuXDkier8JFq4xKYDd0ujDuVhh2N+JwqwesvdWMN1sd2BnN
# DATA TiccdsP+aKsNAzfjdnNztLEZA1/fCPt4E12el9pm1yph14HVLWXqbRSyMQwcBr2NMGhvhLAvogBYZb8XxVtd2Lc9kO+dXifY2gBh
# DATA 1wPOFyMj2YzDVnc1IANzj+UK1ADOy0h2q9kKmnGwudkKhp1OC/hZCKTRhXVpbXWHYQswAiQ63AT+AlwtCEfNXtgDFaQN/B2p+B6Q
# DATA ohRN7FUk090oY3CtzlazC+iIhyHQby8CMdxuAXsFYQOMY9gDtG31mj2ADiR1rwWMD6GOO61+uwn76J6lMgUMV/HcjWa3jIiBe8Dm
# DATA aI9azU4cdAKgmj7Ktn60uQn/BUURFrA/CoDDx/1WEHU2u1vDTVjOcAT4GgbDe0Ca3SMMUefolspj+L+NqNvt9oMO7OzNIAaVabgZ
# DATA xd1eF4gZGHF7CFC1u01QXKNhMwyj7lYcBM0toO+w54KzGK8UxrAry9hKa6sPRAHyFmTrsNXuAtmEYbgRRyMQS/1mONoEDRIIZNSJ
# DATA 2nEw3NqKoOUGSORhr9nfyNHLcnQzuFwG82gVpwVyKFPTQN62NmDLdkPYREFr1N0ElScIeq0QeH5zNOqBQh9tAVSgyoNCF26BKh1u
# DATA dluwr7rNvE7CTqJ1WIvVOkEXNPCyxdiCJYbFgLHCYAQyJ+gCx2iD7N8KgHmA4QBYaQ9DYPObwFqBgmNQ1UBAjoBEonhzTd98QMCs
# DATA 8c1OSIz09Zov3iUqbLQb7Sas3p33vT/8+yD73yjg/wb3f/dAO8vb/6Db/cH+/7et//sZ1ooIpr46dDGXhDcp/4ulg5LJZEkaR91P
# DATA RyOqkcb05Icp3iN4X91fvp5TfYvn82mqvlz+LJmpz3jRzTgZqq9J+rsXB75aLpKxrg8czNFPob/Gk5n9nUsGY37Cye7eGd56UeYw
# DATA q3jPj4/P9k8wOaPyzfT7/sn+i6PdvVenZ4Mv9g9f7p+cDr5sfQPN9o+eUZvv+/BpsKrV7tHeF8cndKM5uWrxhNh8uFb9dFL7c245
# DATA +OzV0bPD/cHpF7vAZncq9i0glR+s1bznB4f7p5iOUslv8ArneYqqit9st0TeaV72m6Mm2JcXV4zFhu9oQ5ZujxyrTzlZoltatrdy
# DATA 4duWlzNQTs8tQDizRl6tAxaeanWM0FLiKMHfHeuYJmRJaL7TsmCU6AmJAed8t0wp/F38ZPhRe6wqNe/F7k8GJ7tfYWn5nltEgx7h
# DATA gsOzdu5R7mRZVMXFVnUNsTJ3FIcAR9WpiCGRIXqurjgZ8uUmdSJwXaZObiuxOpV3Zds25IgvNcCManVZrrwv0nvwOla3LW97K4vS
# DATA VajWlPpP9dPtdev0A34/b6xf2D/VPq59WlEx0nvPOMj9BcK8BCpdnAnz9Qd4Q0KsrvOQRE0M+yzo6shqZV0doqHci1HCR8QWyxls
# DATA XqwxjqEVjPBK6UWsR5RkgA6s58iVY6otrlNU8+6rPqDObhpoVOnORkV37awjw4B30iR8dGxuv4K3/iKuh2k6rppO4VdrJrpUNpAK
# DATA bTpBJ0uEHZvA+LFaRd6hIaY0VZlH1vwf+a37FuOZvplPlmOUpot4bs4oCa/FoiNTJ8xGX+vS3pfz5DJVGTxf9pDbNuJpxNk7wJYf
# DATA zDE+MLczlUGoForEYTKVh+fb63iqB/u/YJDweVkJZQSrig/trCIUGc92z3b9ilRQtDcGPtzb3fti37flAG0Q9X2jfUd7Afut1R5z
# DATA sv7VNH4z43tDnFn6clWRWQ+cF4ssXSmHiYAyC+9d6xdyIaPRMWSsYBqCAuHyI17OOV4ePqsyG/I/YX4k9KkgdmhU3s5BaJFy7bwp
# DATA S1IdrlXWauetC80WqTiUZnc6oeWeAUCgQDflYnqN4G1WgDv3OvgZhqvbu8rUSQ5U9ZRJ8CaZLCc7iskbDvlgwc380fIi/r9gbNNp
# DATA B6wYhjkpy3Ewp5oO5oy/degcqZEHSGew7hUgvpofZNgsDiZmLLoCb0d+plMIVZkJ9NlyaIeEA3AFef4IeKnW2SJN/TFm2rhUkpd1
# DATA +roFrpNRnQfWJQs4PP4Ao2+0+73Nx+BKOiqMLzO2zrlhz/q4cyxiEvfE2wpbsXSHtgibOlbxN2G4iq7VcUfXlcKr5+qtiwf31atp
# DATA tpzNKBtV7SgFd6X2ry9hGTo1k4tvL2vLoXK0WzWag6wPGpKFFl047lZ74Y4Z607JHqv0FD1Vladkv+HaksKtTxVySRR1tFO+IY3d
# DATA D2ZerrAVVal5bqqcUgH4VE4hbawcibh65oTo+gWsMfw0u/05aPi1n4vS+XPWOL8BlbMmR0cfIQ4d7CJQVDOnIGstLHKxCo1ERBmp
# DATA LbI59A4g5xLvgIfpAnsw1WM+FG6VM+vCjclJVe6YYcGc7EzOHS4UXE3/h77TCOlAMewPhAML5ZndkC0n7vCODsgEoOp2IIWJlfAI
# DATA Psa0tYqL4lawZBFXipeEMmBrdSlLJmUTHTn4Fld/m0UYnZ7X1Zn4tI4uckZny+UAz9tys0cuG5O0x2KVHvsMkMPh9Ta+U5aG3FdX
# DATA FSWRJmFXLhL27fSiK/6y1UKSAusUuWoG8WdukVcQqHkZv7qfD7gOF8STwxD8KOUiargPKo6IEVbz0Y4WOBoT959nLmp7fLH4Ctbj
# DATA 9FxkQfryS1scU2s+slIr1JuX+y8RcpfeLeQW2pRXilpN8upqxgneVwq4sy46XUH8+rq9AtkA+zLnOWTq9xCZKR6tXypJvi10gJvI
# DATA egU2gfJF1VljqdXtDWo1pdFr+eIYUgrRwLCi/pk50i0riXv0449l5gqGbRzjrrj8+hyiC7pz/E5Spjm9nha7atGKWutavr2qAtdD
# DATA UEXrnwzjKMpp/ZZSnbMb5cx4znbMV+C7x4isg/4KNoJt0YkxjING5OCr8D2XaG6d97cvSgxCxwikbbDa5HOUIzWMKBfyFZl/b1Vx
# DATA 1dVCR+GuRPr8LJGT+OypbQx7HbGKZMi6JlcrX5fsA3TgNj6H/+DxZdr36fCnO0na+AzX+eC4yn3XSi0HIKmc4aBcX3nDQTT3R8i8
# DATA fXeaWUHsKRVQzizTLMQ1zIZOySRweD5dsFOZb7MZJBnYBpYJYphcQariIFCx/FgtsEF5QLrixkNc7QzmAOLqNr+IWc4RwZ2SiOTu
# DATA S10O/AzMRqn0q19sSOle7WU0T5ToZexhjZEnFTNOQ1ce+eab/M+P80DgNeMFEhU8VvInXVC4WCNcWCiP35CvnmbGTWpMWeqGjpuB
# DATA Nut2RKuapbOq4nO1Vdxdv+aweXVVU/G5VqmmUTwvkylhAELKrob3kEhJl4vZks4NGMKsPUDD/I4i3ZsVlFsqA+SE40OiIO/Vmo5S
# DATA PmhEwJwF8wP4pVrU57Ah0VudPyKE6iNGLPwdR1uo+yAIOh34U3YsB7P7acnx/bqNIFe6WHxbczr+rUqMDK2yeZxlVcYbbmBSubGi
# DATA AkG109QVtUVosKDQVdtwUR+yzx503VEvH2rV0Et+zh4TMD/hSBR7DqkgCjZuyNSV60u72PJviogzYgpv5GVUnidA32+26b/ItZvN
# DATA C9UN2y/0AI9ABdPLGL3jtiSr4wtuPUlLmkNHCgoMoik9jeuXc5RL7BRqb++lVd5q7ahWpp25ZUEXrNAeyif6UwMdCFxgg/WXmmYn
# DATA FLsT+8d5u1KiwSkyyRkw2p2C+q7u6cv9k9OD4yM1MFf2aLBP9DGuPulVColxNEP9VmJWaLmYM+osa+6DTDgXE3x30GOMuMewQttN
# DATA bD9VJII3a1OlDXWeyakCumKBHcIhMjRlVZxV/64xRQ4nQYys32PJxLZ3tSsSE2qMN3JbdZp3S26vNHXdmse60LDg422l0IFm4mLr
# DATA bTu8/e5eAeS4vmp3d9bGq1q3PeAk6/QOhhjVvU7IfqaLnba+1F3xPCmHXHABqPV/pIvfchfonrW337JJ+NS2ZQBZz+5nHTXnNYJT
# DATA 3QhJrdUWYX+ByI4Bs0WWYspnY3iV+BZW8CdF3paxqTrXaHqE+Us3snGZo3nVQGXd8UZx5m/eNJsc6TJtVtQBeqQINCfV1MVJul82
# DATA ge+5+ks0JbCPu1053acMXNMNIM5ad++hwjiFE+CmcVlIZ2X9xUej4TKexuqyGy9362rR56APUt/rblDlJ11PgzoDqM/92YcBS84A
# DATA cgmul6BixfNrLrQVBZgREllAN3ypFOdT4kgGu/RWrrqhepi53iRJCXfYU19yGOgKBoAXdF1YqhEV0VyYHCZDIo2S8kX5ta7aPsH7
# DATA 68eJvreaFGLMNQqIw1A5MJWEhJSJnzEsP0re7FQaYuCtYxQkme9YG6i2mrJ+R2eOrjlu4BR55DAhxbcf85524nQ6bnvd1FT7V1vu
# DATA 3tIJaabP3qseyot2CG0KaaLdE+OH0pua6UmDMtOU0+gtfWvs7//k4BS2hHwDEb7/4uXZ13f3lFgpPPm+vzulu5as4Dde3zRbDsdJ
# DATA dkXbIENZb/aAul/0KslKupvN0xCsFDyMT+VDFrBl4iUwBb7Sz1fBJZXYgcUfJE2vbPa/CzO6nyEBpajj7iW8ieuhEO7LLoj+12VV
# DATA pfUxcPKaDlcXSHCa5dFknsjtFeYelY9sTmL9rpCr30R6dirLmO3/aJyLD0V594A0kIVKpl1JJRhOjmzMJ4t5bG0m29fgqh4rPRlC
# DATA JLThndcdD66dpkQv6HA9mJa130vhgXSmaM0uHYDWAdVTwxhBpa71rgcKBuRrGNzbmLD06NYS/H10c6SpD4OHF6TY/IHSBqqagUYk
# DATA VYsgBBqyJGtL1x0QNXpc/irj3HrXMeYLndgFD7hkgdJ6qamkCVkGmq56wPoqf7E0YgaJ1eLaw4UwmDb/FzljkE+9/e7z/1utbrtf
# DATA yP9v9f6Q//9d/FtbWzuJsUKVny1ndGFNHFmVkTmHW2pZB+gUwITQCBqHqGyMlmP7btp70v0pXf8DkvSXQ9Fn9C+3+iP6XD3vZP/l
# DATA 8enB2fHJAWW684EkKQGD/obLq3DeSNIn43SxAJP+ibnAVpeJKfyUv7ZpdR/FyjJOfyWP832PU9DAyqDKPyi5xYU74zI3989VVcIp
# DATA /pIfhn6Hnu88vnGRkGrh82qxmGXbT55cgi6yHKJXXA93kpvEnTNZA+ajumA47ryDF7ufY/3B3DkI8SNtnzfXt4L1ESf/1Lxn+7vP
# DATA Dg+OMAeeYrgq0DJLs4SqKelbE0z2X+WPK861coVosLnsWvKl/7hCwV9VCD3fai7NtnUzBQbssGA8wJLcVd5SmE6eLijjonjTiy7h
# DATA Y91rRK8huPy+FU7QadoYBcKHXDDyIOKbGvNxB4VXK/pguiA11OqR7y5gOB+4Cce5cbVqAXICi3AWXGamgugnhefPyJo2TbziPYrW
# DATA G4+8niGdX1Lgy1wr0eBO5CJLq/bwDXpPz2EKUqxt5N43yMUebVqiGnU2CzrXi1goyIq+drm8wenCUe55O/IMzJ2PshWtzmsX9oIC
# DATA 4Pliy5eXVPRNRkrYKZ0H3polHeTizWDuWbzL+VNIRqDpgGYpWU04El0ZbM3KD8ZZytROFmgmLjH4PQmyOGvket29TsEeDLLX2PMz
# DATA Kj6InhvuAM+e0XvQkf9TzFDm3yPsOB6P3M7KV7B0bpxA7+JDnpZg76KkuJaqYGltHEytx5MwSbhooJhDdzNe+Vyr2Z6xsY79Kcra
# DATA XnEDaOnal936uRKec/Plwo2m8UvqCA+hvfoxKsF1EtMDVoVzuX2o9fKtDxtNhFMzXOdWcv3rOknpxiSF6WKcoGpdgqO6+uGO38w7
# DATA cs+4tKVyGRDTE+0UNI0goiQaUO5Be4/MXTLk+NixtIbGfDmtnktBSyzSh9O7qHMKmDh1w2C2wAugZbr8I0ZK1EcGZWcC6v5Gs24A
# DATA rzlZKGrEbBFBa8rD6Tw+EUeoHpYE1hieoYMqjjI953EySRZubqaVYZ4fG0CyVpCXxG0jqz5Evg+2EeeOqpv3+L4tvmTUCc1KM47M
# DATA muncJvE44qNQeBsBvLnN73PMV8bCWoQDllrKpE+ofL2QXkXVWQy4sKIuZO6kSKmlZllUuHzucp4u6f4ENTMYwr7yT72o786WscF0
# DATA xLzH/AUyb982iPbuMLH4Y+rcBcdZEd27e+Fh1Sq9yDU+pazu6zieCXB4+QEwU7Vv6DdLl8lvIsRsu1nAhYNiRZzWkJZtLQmNmXtU
# DATA gfzO1gtO3PC+TG7dHzPAB/MTXsp9BFZVddUFcpKEfYT2bbH5lePUT1V23E6H1rCsvsTXvUfaTkNHIV2mGuFBPdanJqLlV2rWBeqa
# DATA kyMAuK7bD0Ie5cDWpKgGMDSpe3c5M6XblR03LJFBhd7H5btNVTpdAOcMc3vPZXjWkHSYD232+1iczlMTYxLnPkyXU7I0HU+kNHD0
# DATA 3pKNbYa3tGA+bIz3zYEgvAelvJlX4lPpGDuSUzRy9OG6oxNOP1ixV37j/K7+0Y7e9NtlJTlPtMwUFAHjwc0Tba8WjuyJ3QG7GVl/
# DATA PJ+73t4htHt9bzjSNQNKuPiDl6B/39fibQTvI8rWMSLBtkwUj2O0aZ8CT/GpCG9dscMZECGlDkrtelfXK6zufEJ1ePXS1HI6Gy/p
# DATA Jzt+63FBSkuPONUfy8KWsjysppg1kVmH6XLM1+ehE358qxTbZLFqcbi/UWUPFxVAfiuw39neGW0qCzE81dWD6dZ0xWBzlFKpfRvX
# DATA +gcX4bVNog8p6MuyB+OafBXTjrJcV7RHVmuV52UF2Hpd2ZAP+LKVpHbL4opLWN3VRl9IZv+v5xzWRRp+j2M8UP+l3W9tuP7fZr/b
# DATA /0P91+/K//ulRFV1PqBwDrnIi52uYvujwgIWOjO4+/y9ubot97p/6/5LsMNegsn9ZoU32PL9Sr0Wu/4EH3QmtVXOcrHXYSdfhsJK
# DATA jOZ710jTvf8gMyUmXS2nr8n3tgCeOA4mwyjYdo4oWNZeDWtk5CO0DJFSBKk/98gRPy+pkKFC3hyqWgSXwI8ysH2U8iOXN9N8TJTM
# DATA Sme3tHxq8EQVZuHLQIqK/hgWt/Q9zR/X2Umxugsrm1Wu1uQkQ64IQCcInMdCefwc5nifOvnuv7z7Jdf2VoW8/wH+/Pb9X7//xbt/
# DATA Fspcf/ebd3+PV9i/+ycsBK4reQj8mXXQL3cFtVz+aZ+pM8/kfOojyszfPTgDqjUuM6DS41iA/DcPzIASp0k7fRucVyit+2LbD4hI
# DATA AyRQJg2eE382FwkFshR0BSffJLSc4QKDcmCu6rOEoORETy3EFdODZgk63pBmzhkf7j3lOAr/TM4IwZ3jw+SALcGmT4PThTLJ1M6C
# DATA Tud2S7zRIVlYDeWHB88Cvvu/FF65njth/Tfv/4pICiu5wycs//7+r6gm/Pv/BI//kcrP/zO89C98ZLCkgL4QiwUiHUNASwCYm7pT
# DATA lgkomES9DhJOMJ/Ah7sHYf4vWHj+N0jk7/4eqAZh+Q2Xxcey9EApVmF6rHf/7p9hKn8N3/9mJbxEMgBh3UQWCPbzHNwX5Rlhct3Z
# DATA yAosvdWj3K2/hU18tw72yPLN+lvs8K4BnLtx+bNKLh1rplwYo3uCWFbP228ZSl3470INxsNUClaMCRvQxXm0BOpkkvWQjQnnfO9j
# DATA sixtbgQLAcvwq3f/8v5vS3bx31VqZeeuVty5/kh0/LFEwyp8NXv+RLyZnr5wkx0YHzo1ZrR/9+4f4csv3//Cxz/4AcgMZncvz3r8
# DATA sRcXYlMFAG9LK68AoGKBKzuhjyoS9sGzhi31tz7ttV//D/betjuu6zoTzGf8iku6V25dqlAASIqSiyqpIRKS0AYBNgBaksFKdQF1
# DATA QZRVqKrUrSIIw1jLiZNJZ8XTSXrmQ6+Z1ZPJmvk6aymKnTi2Zf8F8i/ML5mzX845+7zcWwWQknu6406LqHvPPe9n7332y7NxoJQd
# DATA gh6rsf/05W/U//tygbVGUozJXZB+Y9/IJVPzGnujBFdPPA8Ra+kF0fSDm9Z+oQ7ACrPPYqU3OhsCRV/BI7ESHAb8nGbmcDI6U1ei
# DATA jv6kM5sMmJxSF94yp0R8RdIJldOzDwQG57ksIHsxQowc8edMiH/y8p/U33/78utEzfAvMP3IzzELCOzE37z8ZfJxf/rJ7NAP4C7X
# DATA U4oxUIwrInJlEsEBixzQa0Rw0GBqt27dudZ54c0AA/hJxSZhEVALJDpcRa3p0TQU+5yEPkDysqYv8VXIjEsiv5Vxaq3gR5FR/h0y
# DATA xJ/zIlFOFc6BkqiFojOizkyCtSp6mFCtbiiF7u6BFL3avhGVWFOrhDMdwG9OgcsHDBK+1QJ56EDLQm0cu5acQDjhjYusoe2sx8Wt
# DATA W/jSiYrhjhipBDOwouBh3mlBxIuHkX1XhYn1pnDomnrnRY8kNIFbsuluUA1sgRYtzg5Vo3+YAvLGGKBpnHIrqpdafKq2oJvQRfGN
# DATA MwJCYaDJc160OT+o+WxUMLlAaSCt3Ft/E4owir7KM+PQCpLNVHGQ4mA/UsqfnwpsMhzVHHcAR+rkMTly50K1gN4tqCaUSiOj/s/Y
# DATA 6z9RA/lrEB+UfBeKnurRV4qs/BT50C+9KQHxVX316i/EUYSHztUI6Y2BXewfn3c4TpaBxuSe6Ueu1mJUi6CY7H2yvqwKxeieELy/
# DATA UitJpF0R+bQscJk6mE6aSn58w2H2aL1An4vZae2UYt1NZlZR7t0yXlC+i19+FR28Gjes1X9EueI3CWTaApKpHvz25b8IuQFoVOHY
# DATA ORcM6GfR3NGp1ERkfMgqwdG8X3S6h8VoMJuyM3raaKB7FL4FoMuiJJZf89CagRDAsACBE6BBBRYXwNSFBoVItTvUfLH4+Tvc/j9L
# DATA ohP7izQ6Lj2CYqGmgbd9BUwM8o+po/SXkAGNjtOVGscWQWftxbiDfY6cKGLQBKnRSXh5Wlmc0V+PJuEuDz7WsA1RP4TymVdEw6lo
# DATA jnCryzrm5Bp3NDx3unSoByoAhNF3F1OFDpjk0PWs3b7C4UMCY+QUoIY/B+bw8h/hoAkKamju13CjwWOpRZjSCw0xOKSOZTgTYmA2
# DATA nXawprKi6LqW1HP95eX7zJ+pUf8jMdhX/5P6+5dzVtpCOokuSxQN7VQpbgWe+lWHiEk1p+Aq+q42f43/Cywr3MnUsv4ZaWbo0F6D
# DATA 2+DYpAwl9J42RJmYo8s+2aZc43/B3it56HeSBwMlsfWPrBEUNNgFutBRW8xk71tniJ5Tysj0rB4mUXcwGJ2RDtCfuLqeSnPbbxuf
# DATA VHZdXWtfOrZ83Xd7Is0j3HDorcAXBW55AXcmzMr4j3ja/hlOV9nR04IaeEK0nJaXgnW58EVocqdYd4RPJSWMCvNup2AJHQ+NfqrP
# DATA 0GV8WYvu87xXI+W+u6I3b958AD3CtVHnfNYdIKXv8T2FveSH2rYxPemCxoKj28hx0VJXMJ64PMGAT3GuV4tHFMoCePy1k0I51Ise
# DATA BqMU/bgC68VKFcHrf5UqjPsUTPtbLQmNVCl1aJQu/IF+HlbgJAL+7msqGWw+Unnq/glzoYJGUh25BRRUZQLLVQCiSllRqX8ImInE
# DATA ioOtwJViwnrsabHiRgXMk5843m3R4n6nLDUlHCtNW/OgeRuVBLX0cDA6pEQIdPUp8YAhBrkg7JQ3E1dlnK15jNOVVQJwLK50KS5g
# DATA wqbVYpxhDfzgyqLa70VM8wUWur/7Q2BmYO2WJkae3JorB1Euh1zlKM4RUK4gnHy7GbzJ98aJotWaRzwpqMAkrSIhtjl+eCny2TcZ
# DATA XjvtPqv2GTIG0cXqszr29PeRi9xVt1WV1H5wiw0LVZ2LFta+oddNg64Dful70jZHNonQONMiuf4HVAWZtqN+yVrNK5aM8P8gdNg8
# DATA C/Kxc6/gqJhONePgKH4K9UCpHk/GTg59ApGI1foV1fk52vm33A7aIddtTyvL/YnT6snIvMXcPv2Z0ac3ZC6eGhE/hN1lKFLAe/26
# DATA iQaU1syiODlJ9oeNwxmgtpRUX+Sl9eibmj8z5gqrJyaoOpbPXkPY1CWgIXmHlgCKMHvFNvFEhT2ljQKoSPh9Nsd7l5jR3nmhbjQb
# DATA L9T9bu2aPodONqPfh/8fhH+v+vnfVu/eufuv/n/fkv/f/qQ7LOhQqgst5cBSjAzifwqOcQBtQj5RN1gb7K3oFEjOo9mUyiKuiCoC
# DATA PuPdQbF46rej0fj89ZO69Z+pzptf0+508UhyneptMgCRm5Bn3GfgxgyWWewPP8MRJbYcqlnq8NdsiH+7KeTgIFNelqFilFMIrILD
# DATA jrfoDurSlKxl0WAYNkaRaj1UStkmRuVlOwPSg3+YsQ14AuO52xIz/aeKBuhYBcW9YXWULHkEyqvkkSEPJPNaOmh1IutJr999Nhwp
# DATA wfqIdB5KdkbYmekoKU5GZ2ajIJHDjYLS7Ix7QgFkuGPY9q0+JssTvqonozHtTicmkQEccQopx5e8y+gkOK76gb5pWffPBmUaMi8r
# DATA Ueb82VhEqwDeIn/C3iP/AoY8N9WJHhllQ5ibvCfswf+tLgv/Ahq2oCE0AYKbiuvWFk3ro9MJabgjG7Ps9sdMExwxRJTsBHqM26/X
# DATA 60r7mLWPglsF6bO/9t0u1HXs5e9c5wros4GKVTewaaeLABbSa5gPhMnLJzeZTd7Xgc1Zs+7D9cTGNjDOsZggcs1QHyOkeXfa2Ots
# DATA Ptp5uFEjpONpB95Zn1ko+IfJ6kixxXJoenBq468VaYGb9wjvtrn6tciO+d/wlvqlmkd1JaV756/Qx+a3oEP6HdiXYVnUNfTXamaD
# DATA O/lvXv2U7O9w+/5n8kNEg/2vX/2n1AWC7PBc81WVZ9txskjhUdq0+xHgQCkWpJkQ/HOKelX+mfwYpmdtDRM0Pld3LVDr8myoB3jF
# DATA JLgJ/VT99pOAxPvVtLpUNaHFkToCfe4UynXDKcSDewDZM9CpCFfZXD1BbW+Ny8ehsDmrAOyR4xGo1TXRKZjEBfIjNuQqEHk/7W1t
# DATA f8/dT0Z3aorsbnwcFjFvH27uVrzd23ng1V+qcV2cQMK2Q6r0JWy6X8ktSTZysSnjjoQV/SPqJR/RqXrnHTJwlB6eKwzs79V+J+XO
# DATA P+CQfpG8+jMiauCSWz0gdZzQ+/uf2H9XTwR8pCgd2ptBgfQr8OBVj8jlrSYauLeqBAivlV8mkL/DOHl0x+PBeceldvQPxGXhRd5h
# DATA p/qSgkWaJXlDUI4YgQ5pVJClgcof0Dlu1+H5Tmf34c721ufqrOIvtb02Huzv7JoH2zsf7Wxt7XzKYKryEsrnQxU7xtNh23SsjDXn
# DATA zIujjppI0ykmEe16op8QdWg7OzwkyNriZSpikiQqIqIUTzN1VZr7S/ISRFefX7O7AewKIMDs6wSkl4oLGcJxq8UVjWsvAnoXm1WY
# DATA csLms2/tcPUEEIIDtkUe/f58LEVxFVXlRwMlXTotcwyPuVKwv6LQfIBA2+n3JIh7EF0Q6tXEbiLDIqUDJtVL3uNmuG5nJm20N7TR
# DATA HaI7l7fCjKHB8Mza0rqC+j6yItS1tE7miaqiGaVUstEULii5+SQYZAFw0DUeAwDQRnxGHIkuOgpyrHJ6y0zY65XqcKxbYiRLQdXq
# DATA VVC3eiYrdxZTnzlPdbqARPOfFYX8B5QA0XVQtw2fa4Ex3CWZlO/sjcMfI86z7aSdabbDQjQNTE0whyaECErQppoNNdZrLzUUKPci
# DATA kMiYYn4uIs8poQypxNdkjUgUYwIbwq/JgdqaTZCroOv+P6KDIfoSouiNsSShyFynHtbBGZb/SgGlmeQufHKQgr5gjx8at1TGXO6c
# DATA qGuhvsWZeFogFS7XEZ7aXFjNfRbIwPgOH6p7NuBe8L2bPkIrWnOFctDQEwo60p70cPFxb4qqggZ0Ee2PatqpixXt8jczNQvaSg2/
# DATA x+qyfDaa9MxvdZOYv3J/Y+Mp/kQqT1xTFzKOr2FFlTjwp+QBTwziJ8gRfpPgQipBhOOWQFR/9RdocvqX8guoARmzKotaDfqOsXp6
# DATA meo8PNgL8Ncfz3JAeoU/jyfdZ6c2jYoDLlS2FIxXpHHSVAH2StFYMRgg2cmHz2ugkuXk3RKg5ov8nJ+aqmNRad2p6jxEpk3SP6p9
# DATA 0MxfwIocJE+n7beyD2Af2FAbVSNHz8DrW63GrX+TSjIK6bJzUHLXuFZCCQIpqvHIo6vwggDrIEmAKU8ho0mnCd0HGtIyW1FXdjzo
# DATA PitaWGWFPYHrh390JmSdCBmzq7wVNsCvHKhd9blJDa8utqACB5RoJfxAom78b6FzPBogbb0Gs2FPOqsc68A8dODATx2wC3G0GSYY
# DATA AVcCDbmInKMGdTQo/L2gQ8EXQ8IBk2F4YOjicMfD/rCX4uVAvNdgcFACbqH0uyQJu/ct2g5g5lJMC2o1AfHVM6MUeeObaXZwu+0/
# DATA WW1fe+wcYQERRBc0lsvmBdV02ZyMUl9ypO9GE15ZkQJnEdH2OH35d8xBwIn9Z8h/WWT9FagEFCEiwfYXie5FQle+uBfi9rP+8IWT
# DATA rIj2Gw5LbmJ8wbt4PBm9OCcjDp0mh9XUky/UwrfSo26vd55a7aGhELUP3rshkuM2ltuZSyKoOqIStQ+CsmynB405dBVvVXxjMpyQ
# DATA VZR2Todq34wQhJ0+XHIx3UAOng0tMRnGqAkPjwmJISGb0rVR90r/heEZUPP7Im2WiwzHuwNmjQJ4cU2aXg8tnYNJOc3+qPa0uIU5
# DATA HCbohPC0eCurHfzRfUVxa/ezAABV+PTQeDglJ/6jOAIuAE0dPbqNyJH095020c2YHVRdKFCmWxVu10MJK6Splk7IiNRU4B0B1Ad4
# DATA BhFqSQh7SV4llK+RGNl3HFxQccC4L6ozSDrSi5TiqakSeMR/65oudE1hTic3RBBQao4pVFD2hL6PuE0NUUrlCaUqkGtcoDYYq3IR
# DATA C7Dnbxk/oQZuGmggS5b9h5eeigbnUaMSwo8s3DsyR2bh6MR5p86Xn/4eRCPQkYCc83MUg38BEi+Kul+jsuTn9OQrkIl/hx43Xymq
# DATA 9Nfq6W9QdJrkEOmTEwW5L6/iSLXgKk4BR6gWNW9e/VVaDqloksYCLFQ9EcrF4LZBgpUxb1gGAmy8ZbWi5kiqx3xPgspNhiyx+ymv
# DATA U5ClKlTxo0Bm2Dh2T1Z5oNpqIwaw0ccG+fEwo32D04JiE9h8kEYN/io//xwhd0p6W8+8YLR377zzTnkDmE7gUq6I6r3OD9vr6zgm
# DATA sx5MPZpyriOrthSfFaPtYFFMNzR8juB54OWB16G6zSlj0znO2JMXS5AYAR9ycDrC31bdjEKgPVPnAf3lgBMf2L2GNgvbIbjX4gda
# DATA d+cJa8xUCB0PJ5k4GIHHehK4lt+1YQ9F+P5kNES9Ds2ouv1OKad8EZHrS4J1eJ7gmqI+NxN/oK+hsCTo0Sg0iJrY8ZVcGzZlj/zp
# DATA 1y9S4RyDS4mSR7Cs1Be4dUBXbG6pthuotdhdRRxtgJih7rMGH9uN5B7BQvqE2tupp/yJfPmdZP8kVxy3mCZ618Fp6s6mJ6NJX526
# DATA /vOcw2eH+Rl06j5fyignFllvxwArPB2Nwswxx9rI2h+WdQH1gZP+M0QRbrnHCxdE2IJMeCqte13QNd+XKTJ+YLzYiYPltTbB/uqr
# DATA XNm1kK5P5i6oWtRdjd73HBekKJ0RN1pb04VqpknrdunCa9rlL9+i5TI6f3PglG9jaAVUqw8pWLawV0DQGQXTPDSIv0Q/LIZuygeJ
# DATA oCIVw/yh2vXLGEpt9Xz8GAVABrzkR+pweCHRthJ7guocpCHOFDR3nNY5ZZzupaY44LEIx5EnnQaDmikeCIwxaTnuDdixTIRauF5z
# DATA 7BJRg6J6rOw1md5KbUCJhszsK1loMh4N2KcRn6kFWEZvjhk7yTrwslKDqGM7ItidB5zmXivX6sktoTEEA0//CF0oGOXHfY/u53ua
# DATA TGKBttcmks6Q/MowBhqrpLdto/hETEcTpFJBxTVAoVbFa4c8iLHHBRNaRfhUgGLodg603/rhaDSoScRD/psGvTelVTCEg9PG6dmG
# DATA rYJCDRLvZqKbx8+a6Iyk5Jl8DH/UaBtJi7QOsDc2afcDeu3v8wl3oWkGYwdc8IiLSyFrQCeBGLIADT8t4qymrrQ3eFt/5IuBnjSD
# DATA vD84WSADWDln4U+YJCxz243z00Ea9q9WUQEmL21MX8BhIFcKHDe6e/slsiBzcoWfTmQcgc8BTKfRG+TgaBUanrRO2DVB1cGpqnOa
# DATA K16pH4BPCMqo8jcwFf7dHyLUrXxELpeKU0zys+5gwGjjt/jbwWg0PuwefSHrA/11Z5LTLDpGW6O7tuIOOfDV9BubivJ8jFGpsm3D
# DATA SuBQAdOpUQJgpxBfU7UF5EZrccPM/6EuaL4WSF7EzCXLtAXXOFRXq1KgwXYhRcAnha5kAP/wV9aVyq6LczdAP4BI1zFFm/3EWJ5g
# DATA ooE+a1EHif1gNOsdD7qITpo+OwJCkC3oGvZzAu1CHT7gQhmwt9+iCfgfkv2tvZJBqaUeTXrGAMOWzAWMpdbwpLfmwlNivzAzApkW
# DATA imneRXsc3Ax63YH68vVm4CfkVwSWiz+BWzpc4/3xa6cp0yXXXAZ93lPvHunoCtNPM/6ac57M+JzDlFXOB7aLSEdi4PPH/b+jdf9L
# DATA AovCEX+yv/94D6Bw4I9lHP/P0fKGMCfSRvOlh6ijNwcY/3+OTlY/M7FE5ZNXAsEHY11weRdbXdCWfMU2qq+r1var0A715as/97uN
# DATA djoklYKewc+aIatmY9MPXw8Q2SGPKYve3bt3WAR4MemeRxuRtJpkcfl7TlObVJhbe9c2pwGZ7U5slW5kMlOIdcAl80vrNcO28BM9
# DATA jL2NrY/29jfWtzq44zqPd3b3tbTGVcpu0BmLtFgLO63n3T6QeT+cV9649VnTsps3nE/Uou9yES2lOWe0sqPhkUYXVb/txY6F14Iw
# DATA J2JIPuTRcTYl2b+74z6uBMjfdgfX7T679HEwsDq0bt1ZzH3o78jY++qvkvXHm3XnZAEwECMFfZl8ppoMnMssNhA7l7leIrGtATNS
# DATA tafwdg+DWNRERP238xer9NK6J/wzozkJ5wRDCX8tqStTQqKvex4P4AG6uwOG9u7qlQZg+68+XKSPUSpvYq6Lk+6ELDJz/JjYjTHm
# DATA k4SymnNHiriRQK3kS+OTEZENHeOIfSHdL6+v8KK0vdVbgQMHFnhf2UueHUATbaV0MEYDmIya8eVw3DXs6EmuZSRH67SxgD+Y8a2P
# DATA TuWSF0VmnUrEBMhKn0wwhcZBqsZ+sNq+Wl+C1uQsw1o9pGGGdfFKkkcLEC4umbnxBGoyXXm9Yk6qBigkAFogd1oOwi/azmRUd8qI
# DATA WfPljP9ikdDihp5Kn6ZG8vLvUfT4C/S+/BJs07/A4hRGTg5j2t8GkHS/xk/pOQuuX/LDXxloOZoS78qlHqINBF7SMqV6Fuw9rWVm
# DATA w72zGOHcEdtjIejhFP0/GHX+p3JqyDcZceSssz75BwkWAMR+NhaeffSAnAv5xC07AMJzct3T95C4vj+p4bV4dfQO+CpTPFMhE0Go
# DATA 2zlqYvDWTxEACGCuNY1IxZryhpOqqVNP1H/B/Z+2f9Pe1V2tC2mUm8nFJaa/hNuU+UkKlmZyAMrF8QlAjzfVH6QNQLRYGgh3i35k
# DATA lwLbvOKC7AoWtfg1LH4bkcmDWIKxwq4vEleLup7r4Rwxk4xo1jchfzF1WhaSuY5TmVNF/zg2hhstv+6YtAbFnInxgqpRWQRVfMQr
# DATA kHqGyrBlobJzO3AZGE6C3qguVvSmrEca7B8+/RA71gqqJoFxHTrWcncC+TUcH6u/wSLDVwaXK9yIU3ZOLRXKDLhCF6bzDlvWpy2N
# DATA JraVLp4aRklopV1VtDpWXgmBhepppVVZdstB82OVzvABFCMrqWfDPmBMK9btRi0CZiozzhDBlesAwrBNnWTtBZTB87NMfjDVAPc0
# DATA mnnXDaqXr+Gllk270QyGVD3pCEJwPMmLk5qGmDC9r/syWr3CeuqvlQFwIQfqDtHZlqtP1NMdrxJHB0fSdDvyWmAIYgqBxXtov0Rv
# DATA Q0QT7g8bRT7l7D+1lPNGkdXDhblC36eIqyJlTwUHNbxwzrRFwTgjuuZxLOGYx+kbkwIYvFrJDTY1zTligUwIxu2qPbLyvDtZGfQP
# DATA Ld77ihIU0sUDk/4vo1UxQgABtf+M4k7+gYJBDSpNqbve/taekp7+q1TbkLD0C7xzSTnsK+1yrP77nyQ8JM6xtmNckC9mkx0xQeNE
# DATA vpfEZe2ZVKf9KJ9AOmBVhue/WTo1yN61HyZfLASMKhjdBv0f5b2O2S4HvAmqF7TaX8UbDLFF3AAiqe+Kprq8IZ0xB/tltS2HG9lO
# DATA l9VdimzvqjEC7prYm22RcxmihcREORWHE2qG7p6Xkt2saJeb/wM0ItykhZriBwanib14jeJS7yCeVxPy6H9nvHvhwmxfHlCFbc8t
# DATA GGpAdiBLchXqbuOEky8Y+fVffV80jHz8c1T1fg0BGvpa86vKEDE+0vfJE811t+UogJK5dlJpvji3p2Ae/T4wVLQdreLgNsGIORZT
# DATA M2+Zt5062vctMrOOOiq+RrzOnjNmiVkZzfsCyNxyGkwhaTb2QbrHPXC3uGNRfoSDtWl0xFZ/mIOVCMWe6v3OKkbzITebBf6ihJKL
# DATA vaSzcKVIWxP4gza0nzl7BW60wAI4YiS+vXy0Q2fluF/Sy1X1WBwXzhxrhDM1peHbcrstC9FYeB2jClGsdyNYZV2+JNLr5b3HsEHx
# DATA O+ADXgmy8quN5QqhUPpgjudEPRFSS//4ygJcyartSvdTBoLzHFV1aoX/mSxonk4CIaoRKSHUdHy9COv+JWPnuyB2gcHJGpYiI48N
# DATA 2H+jhQD83NHPQkn2aLEr6O0Nqk07UggJ03uB9QT3Ey+kPgzMuIp/CjbtZW0p7d7rO6ugFM9bGv+y9xJ9MKXgVCNn/QZ4osy5qYgL
# DATA lXCFAt9Ng3YRKKmFXiO+bK4Z2dV4zHEAjv7vTdl3oBvzNpqplZUe1RqWayhYXGdrnajV8Qc36+pk1VuKJMzSd0Bcb40PiaoxZxz1
# DATA mIGnFdj36gsvjuuMUrISni4FZTbd97oZRYPS21I0Qk0PaPvjze3POtvrjzY6n6zvfZKFERiRbepQe8Sai5RzKxrkz7pH51eaSW1g
# DATA 6kyPxiVAHaHlNKrhEg+NUEsdqnPHrjU58+KEg4grxVkw4sqPfPjSu9TdBzbBGAXMSl79rYlCBUOjU9xo1L9CUUQq0bVm3Q/H4FyO
# DATA qMz/JQrHfyq9GSoW09FIGhugY8SM22vnmc7/27RuKkbvB7y7kLm8KGArNpJdQ4h2Okg1tu2t49uiKt9FYjuMmTIgRJFndY/ERBSj
# DATA eLHHbTv/GuMkJ2DX3lSfOazEAzqHRwemZFvOFOw9PV3kI5yFyihiwPO1UShleuybuPcyRdEtEyo3snKxeABT1UXNZVXwLtauBJeV
# DATA fHq0grWuQEWN3srqaqR+h2zbNko9zfsSpQ3bchgW6aZtLGDRAUjrzuEMpXeEDFu7/e79p8MrKLYicaboXUaJVDlrFPlcIQWKRpiq
# DATA F0zv6MBV9tG7DrE2i+hyzUySgKE9Qk/MqmVxFhvKL5/lhwxzbGj8zsONzvoDReIfr+9/MseXAdsMLIWh8s3Zw/ARd8wGBEU5t9sY
# DATA 7IXyLsR3ijtrUDYWtMk0SQTyzhWK6mQItBQrXVw/z13wIzZMQzK6lOw4vVDXgd7hccGTjPXiNkR1HDg2fiAtjrnciea6SD/a3dne
# DATA 72xsP+w83Hm0vrkNykbpGyFG/nh9e2PLFtNvrPoDrPdwzXVwOdRDbxIpuAvANRRxnOP/0M4c2goteJc2PejQVYD9CXySgr280VrU
# DATA McGds4N078mHncdPPtzafKCnQjeEAbUh6EQoU5aFrR0MKb7BzMuBa/RCVf8QyR6qfs66z/PlCOS3iXxbEoJqsFcjG0d4fET3DRfU
# DATA Vkd5HWkRjp68w7Sko5rnvtgyjmvlpKdkoQN/vnYomvt3b93x8WgccQisI0WZ67AG2t0yGTAiO2YV/XfdKyX7L/WutLklKr0Io6N1
# DATA m/OHa3oWaqwclVap3urKihbd4OhsmPecBmMBSlJr5n5Rjx+TrO7YUtuZOAhz0LeuTcJiBKi9dA0q9W2SiYsINWtW0LJLd6l5mwUk
# DATA 9JHG/y1d+HhpCHMtoT64duRgY/O4CGSw5tLrtzF/ob4JzuYSK9N+WSc5iIldjdoH6NGEvzLcSvR9LNaKSy0FqmpNzilgVPcA4345
# DATA wFhApj00HpKCWXiZJ4iFinhjrpO3D3k29TqCJxnPw7ITSoKV+YLqIb+2ViLdlMhYa5SdVAY6iGE31WJbdzYdpX6w7+t7w8h6S8OI
# DATA ZJpRHpYtaHzCvFAirFiPbZGQIuRhpe7p3HBL9/ja8RlB9NFXbjL3X9wvuzlpKAxPUZRadz69W1GObuF/xY2n5Rj5FSPgQDr6B6Vv
# DATA 8FZp+b4rIfxRPpn2j4Gm8iZv1Rx6Jw9DNmfbGvJQ2cye2FdFK60zdEkplbWEJLP+gs6pKnXNltU8RpxC7TQS9lDtwge6ylbQCEYr
# DATA oomhxR31PLWx6eoxSO04UreySUFq6E9MjFRnXoW6j+TCd+sWf+qRLZwJ6TQug41r6fFsMDg6ASegcX4KZ2o86T9XBA5/ZqVRsRGP
# DATA E/WXEzW5sG+57/xODq+dMkDPGHImfRKCSZqKGMTF/K7CcjElyd+sa61OJeIAl0PzFwIRTs+57VJ+nRHAAoYdekp6gvDpmCG5V2fO
# DATA blDxyTVlhHkVXU9cKJu92E24TBCQy9i2cFzcy+oAZvulf2FeYKw3Wgv0P+LSSq3aGA564JpCuVUPATQCPvUF6k88z0zRhP6RLcWz
# DATA 18VlbqrYlbp1n64ndi9oBYsL5/MXo1J0/06yhXhwlM5jVgDUCmQaJT5RJOPZoRpR8mR3KyHMeMoky7BuhNGrZniSF0VjMa0Uhes/
# DATA y0EAHVCG0iGTAN685JFfilnDn82BTC6FLCwzu3O1XoanYW+seIukj3JH6LrQ60eb0zceba9/uv59UKSCfkxNHcUPxfROuCy6kcxB
# DATA hVWUYcERlW11HhEC6Zq/r+x4zV9W+16Hhdqet8JCRypSDVxKY1PadNF+9Rz6FNXrBfIN2mZXRLyOwV0blmcqLUG+jhJY81FW4trv
# DATA 03L7QTvk115tyEjANd2AtjG+h+3YdyCvJOLaWBweNJqrE96fWLQkFooJfu/FlGEuFec+ZzpgAZlMPeCFQmE+4B1iHi+bLDAO5Eh/
# DATA 2MtfEOJIFptnPdSziaIJFo7HczCXacPJTuZhDkkALYk9NBduhxISMkSC0xczyBSvIozEDn876B+xYgazmtIbcr6ovOD9oaffQd5Y
# DATA YFWZd8qxYniYXk2KNjRKOZiq/lSduc0pCrHyu8wHRIuj9/hOVzoAz0BPkcgf99xBSVbrb4SOLnNRM9nLCQVvnBDOgBOmi4730QyA
# DATA NZK+9xZZNGiq4RbOb9uxPMtFjCzzhgvwniDua2yQmI7yZXVIJ7kEberl48L8OJz1Bz3GulLXC1SrgLdeBZDprdpButzjJAk8TRSh
# DATA QlWiazjqQG9RQmg3l4w3QQG3LZutqPRGTLzbO68CWWK8ypzjoXRAW43sAuWwM5z18wCymuUv8qPZtHs4QKyszTSa2Azc4QkTDHeW
# DATA aakxVjsPVgbap8lGy8TymLThSKDAEmEcL0vMEJRZkkydXMnyxKAKhHlGbFq4hppQTAdZp1S7jMcDlGU0m7burK6yippSQYoP98yf
# DATA G27Ox6u46EonTXLRlRA4yctfkfvHso75f/XTqA+4BdD5pQYrpbxM7F3+T6jIAT/0X6ujjnnh8LrIlE/Jk0AYZSIkjs8sT2xAVI+i
# DATA J9t0D4dDN8hpJaHOvLcM1dKNnIMrs2huGa6P7ygikG4dxBv3s8h+jcTfyaQt6mDCqrZtt71YPWzWRuqlJrIsW5iHL2hgkXxZQF9x
# DATA vCmGur0+l74e552c0glUXFDSydQ12UiiNehhPmkch8/IPqQRUby+k7uHv1sxiIKYk7ho0HrxWGI58CTT18yaq+BKM0c5JMA3XZTJ
# DATA 4D5jAr+s1wFVEIHm5WEwdqpNjBPzwaB6G7MhOryf9gu41XVGX7TmQcW7sg1VUxcAvIy563XCYvHWdf9OKd8Rke1ISihx6qTnfWaT
# DATA RNmuzhWQ3OhuSxxaLjmISG/kdEHSGnMltQs7qENenCoFreKIgVvOaVKEjzonTQc7lHBfbo8ctLOFHY2jMooj7iEaE55CtwmZ24sH
# DATA IDSyjBn3RX4uMyZdkZDbNDwiHN7M4yKgbwyxoK0GOgrxn9HbE1jWf3QsB9/8abV6hgDBmg+oRMp2Aa25QLWmVTdwo+WThUWDxILc
# DATA nU5OMES2+Nm8rGCNBFxRX36FaBDaNVS77ULWRhP24Vhtrn1gHIHqKrTF9TTDLrAxENWVZOLyCKmfqZztHw3QJ3fG3b5mkYFxCNmc
# DATA fVgnVGYq7KDMzjNweOooEgdtQtyS3N/ly26TfbNARqmH/YhODvwfJge+wUTJNZ52okHORbWsHVF6kDvClBXgF3rKm94K1BM5Bxyb
# DATA ixxePM4aIhBSfaHmVJaElDqyxGVw0Vn8sGvXXVItGCDtyCw7m1U0YtQSUaaoe4UyVd1IeTaRp8MQspJbmQaEv6Hv+3ECEIpNUfGP
# DATA xSIt/GHXIlDXVFOAtpLNmRorf5HdUcpdddf/4KpVvV4dRhp16wmUSm7YlSNutjlrghQHy5v2KVqsJFXvyZnBiCsGQa9ADqb/r/gq
# DATA eh2rW+wgV4TXY1axwWmlkLaROjK8iwHcdBl9tLuZjxt8GcVxZ+WsOaIhmWmWoa+zCjYGNlaKnU8BG+JDB3XM/cx4B5TDsVNN/kiN
# DATA Ps6bWL9ctFpKnk7RV6KfJQbVsrkxtaBjB/+4xlS5n77eZOm63th0zT9nVeJ2GW77gsrSiHxhgihb2gW8Gb0tM+Y7BG3jDVjfiR3t
# DATA IOaiQhsHqqexOvmHzrtKpa36GmMxsNSKDb7EMt1edzxllH0vLLM0ldgi2obSvOaOrtYkN+f0lPijJtiTxMUxshNLV6ENxhNTyqA+
# DATA yzk43zzIX5fjI8q6k72pZSTthqvrgGLT1EleFLkAB9st1GKl2TwIK63nCjymF+dai+rFjDS0uFoMIaoCrZgr0BlB1ecWUZEuJq2J
# DATA iIoFlW5BTZ1B93w0w8htRwgJ2eSCtCRglaVSSfQuBUu6tNgy8o3iQ/X9Bv6puIi4bTsqWvcSbjIpGza0UCrl14QYZ4PaRSlanz2m
# DATA zWhWD29BYgkNPEw/g/kXwIJmCzlrvRnETVRpej1T5O6Rvk8t4vJKXpx1hil81B3L69O8pAmZzrL7PJ/0j88xPp5JUXMRVRbfdM2y
# DATA tT1v05iqy1EBN8Mt3VUyMtJr2xnJBLIKpb/lzjcMd9Z4PtGuOIkcvTp1rur4GGlJRQZhJ6DKZWzqQS1d6Y77K5AdaYVyd6TkZQBt
# DATA 0L5Y0YigY8A6o4iBQf+wMcn/WInI0waaETv0tua9Q5b9iZrxgXp3oTMB9fJuj1NY4dSejtREjIb9oxro+tduE8bi2QmkbgoKvGc+
# DATA F+oyX3cC1jjucAP+If83bfF6OwNVhmJ1auaKyD2bbcqxlXHlTuM5UnJPEKsWuHGoCY5/dDjqnbvpenRPUYlXW1u9fTe5leA/arbK
# DATA E0R5ydWgXoGMFXmrU75Sa3B4q0of2JK8a/vF1kgdn3Vw3QKDVh3RQSoSSpHayGqYUFEI+j206H1pkkeTWzah/Hz96qcvf03oLV9h
# DATA MuiXv8PI+1+AEjFyJ/HWgHkQ71NUSDXA/lil4aKUYgQLpqT2SR4mW0enNcUYVakEUmenRfLkyebDhi861ii9C3qyQaZdbP+Ig6ru
# DATA rt7NqsjC4psvPujazh4Osy6mvO5OhRoGPvaluW5hg4TwSBaDPB/XbjOjjGt9OSkEoSL81gPmIfwerefl1fzJy39Sf//ty6/ZBAyZ
# DATA FgirL8zyHYNe+LVJXamz9ZG59jXMvjeEnDPfNPC/WtyhX7z6SwCQ8JNrwuhi9vqQ05XLXcYK/a0JXv1iDOBY6EZgE9ujT4Kir6QQ
# DATA oOAN0JKnntYcP2uQKQ3/dNTV+AQUqjbYKlKx7mUa6bipvroKM22OoYo2yIJVgM1qmZi5MNdbQ56ohmYOcbNNctRJgRxUlcK/G+uT
# DATA ZzPYPo/xTU3It61Opzc66nQy8WUDfC67/EktNT1LwbFjBB41rQNt1DI2LZ3XTnotaJcFMRr1qz88HhlY2FiD6pZJcfwAW9d6jJsM
# DATA OL0S43rSMhr/1koqTndRXuFLqR/LxU7LldUqCWzZSJ223kWjkqorh9vi8in1zNZdllNmgbrQ6ye7X1aGE7JwMaxNRwB3yPRXoC+x
# DATA +fh0Np2pm+x5Rx3xwazoP887zyaj2bgW/zjeKV1KDad7hJsvJS3AVK0pwO4qUa6VOhlQ0gXrB5+wyiaOwemqsg0eLdz9GW+kqIWJ
# DATA xOZPvesxFR1qZSVqKFrtUPW1G7cDG3i5jxcim94B6EPqWaHYxJQ58TWxboAYbwN42E+Ny+I/ULqoZQ6NHo5cLPeaR9qAyWnCARII
# DATA EenKjGjcZE6Mz5keN8cZQoJGcpxxe4mgDAk1UsFedCclplkffLs5zx1+Qrd6dwz8mxaBf/Bln3/ZiEd+YFDe5G9yHMTfMntSmPQO
# DATA hDh/7v0MeLZaCw0UyYdni7lIQeWsigI0NfmXJF+yAkH+ZQ5C0qYeHw2nA0cEcdwRPH5J1zoi3CNgcaOCLl6oLUTnSErBXkuVxAVn
# DATA uw5FdjoPdjfW95Mf04/dh5/u6r+3dz7a2dra+bROqa9tM3S3KxrHPWzAtqpGdJbi1Q5acAVYHE3jGF7U4D91frK18+B7nY3P3GuD
# DATA K+1EAqVpz+ENrTc7VfKaVEzN24JaxVRP8mEBMQrd4qjfb7GnMVhCh9PW7QwECLWwHXQq7XRw93c6sHs7ndR6aBf9Z8PZKS44/Nkd
# DATA NPY2P97f2H1UT+zvT548lt6F9Jz+qVEF9WTQPT3sdZNbnWZCTq/9aU1fLh1BlSQaKVfW5HXC3DG+l5/TVSJyqyLxee9ccdHTjRf9
# DATA qXAV8ACdc6rMoPs84NAO3OfckieGZzqg9OXf26uGuUyae0fgrRN1O53jaorwohLyTEAz/Q7AmBQ1+4N//d/v8X+n3cmPDhUNGp9/
# DATA c22sqv/du3sX/1X/8/69c+fuO/f0M37+zjv37v1BsvptTMAMnPJVk/+Drv93bqzMisnKYX+4kg+fJ+NzxeGHd5Zu3ry5m3d7inbg
# DATA 9kgLBBNENB0MmUAtTpFMT5Q0/ewkFqaoyjdULUvML/WdTv8G8yhQLKB+val++iyfoi6FfwIe26B/qH8CR9F/j4ol9JmCS7kqotky
# DATA 3Lp0kYlpTFFs/Se0qf+Wqh3vmdNXV2trns76PeoDE1/dB1QyKI4x6vYUkzoaqAElxi2ANCFGzWCuvmrQrJNR8gtEXyvewwmIVRNj
# DATA iMbo99SLloi1IQ8qFCY4kM+GhCxJL2VfUU5PZYYu4GnFtNcfNvpFdzo9r4V+nu4I0kfky5yIEEJV7aQPgSAk5Y+GmBi9SxlsTvX3
# DATA zcSV0blLvPQN/rdGw0Z+RyMnrtUfjmdT/dJM7/ZIm5V9FTso2fQ71rTz0Cjii950uHgN7q54a1cS0BhMXyDenhbP1PSr46C2fD0Z
# DATA 5meqjbnzAw2b+tUfP0TE2/twcPC4HFNAH+o6IYjSDmZ93Lc97HT6w/600+GekaJ+9IXaCKmDjWQND6Q6MRGt0FcnRqFRHJ0oaUD7
# DATA +V6QBcRAlVwaFasNgQU7bANOvP0Fa3QG3kH4S03e5Jz+PJ50n8FmiDq+enP0RD3r2jlA2XU0m4ozoObb1K1rTuPjabU0kAyasGzv
# DATA zUDXbr/TWFX/bw0GO4BYaygDP5rNtfRykR7v5qejKdO6Qmt3KEKHlrabYMXJ3t4nyXQ2hJHBYYASqQziGxw3cC3xL1xQWsHGRMl6
# DATA /TGmDuGVdr/ifYgenJ8tfzSanHUnvby3/HgyAqfZxC6nfKv+gnd2Bi5p7mzqwgUmiBNIXbodWsjwJQ4oiO72/MljZ4BgUHUGRhR2
# DATA aFczeKpvABxD4YSjISy1mBfwMx5jULUIjl5hd7xbt+Q8OrlZ7WK4e4HLHqTrM9XDSf9HjEUByuYPc3WxniBNs5/bS193ChCvvr84
# DATA GrFKETP5o5p/oNllHT5GugjTQmsi7lr4Nmtw2Sw+jgcQPzycLu9zgg13ol4sn52dQezP6bJplTLc2BbDmXXcNhQPyRWFhm01gbjk
# DATA 2h2BkQQn9eONfbasr2ULeHqrjRLusF2xe2B+wIKLWwcmsAX/MWS7Zci3AzoU2sPw+iz2NV3TkSFo++jdeQZSjQ7AYC6OefLObW2c
# DATA FDbKMhMlZAPhirLk/cT/dp7l0CdeIMLp3ijSMlKX2smzvMRRkdmysLPqnsTc4K9kMDR+kCRBRC19VRZj9zjJGr395dUMNO7u7e/W
# DATA k7dXb8N/7sB/7l4Shi1v2PeS2/GmpVlP0RD9QVa6+gE2xLyFwc2cHHf7g7zXRI6RaAdwO4hMBm9GFqIWtVfWk33avDHrZcXk/d5n
# DATA RX0yzFGXzBNzH0zI4DxzqooeJY939vZhV6DHrB/VCp1Tt7vTMYXJWcOcUKDgm3pSQ7yKY7XRp5njV1LMBnCIe9OGvrEg+qVXdR0K
# DATA wLMfqdYbs+lRTC1WWlm/GAFh7U6psgajadTSHwDrfWt1tbm66gXNUF2N6Y/AKhUPPTTNcVldK33TinaYzxd/0S10iZpfumH7nNn+
# DATA cldVp38gbMzD5/lEyaEF+MAXfzzr9kCmG027qDxuASBPtz8kG5RxjYebn8PiCZgAr53kTaHFUQHowneZiZrV2WCA6Ypqk/RgffkH
# DATA 3eUfrS5/t7PcvrhTv3PvUn3jxc2Xyqck8vZGOTHr4/4UpfeezfyU0Dx4G3OSqw8xYG5JB9/Mis5pd4wCCt2JQEBZf7C/+f0NNICo
# DATA m5e6O4EDWfpwc2/9w62NhyiH9U/VfRIfb20+2tynp/mLMdgV4enGZ483d+npaNg5oRy5tgqTtdbOHbsymXRqtndzZ2T4xXB0NtR6
# DATA gUTXROYu6Gkd2gEPedAB2yaBG3ewACEdrmZ1rwR81plOusfH/SNdRi7ravJei5qAP767uvrO2ne/e/vtu+/cXf3ud9f0rQVLYQ8i
# DATA heaNbnOIntsJ90Lt3RncYAuziOAj/+wcZbPIyDqwe6cdXYwGkQ5H9DzNGrPxWMnCFoVP12duKNs7nd2NPUV91Vo+XP8c/vl0Y+N7
# DATA 8O+jne39T+CPzzfWd+VlpWyhCtXaaAJxBth8YrtF/mPdCRw6hHFoBz0CLoANSTO+Gb3t531TjwFfgM+Sw/xoBAAgpqA8Bpxah3bc
# DATA Aczkgd6S7bbcrfYxdsjsbmvs8Bvf2e58srP1EOo/LxJ9Bu6jPfI5HVfgaz3WkJsbHKDd52eWjlgCRd4Vhkbh57jaEr3nB/lkpBho
# DATA d1gkEOqNB5bheySpaCQbL066swKDP46OKGHEqfqdUAMJH/CGc8GFzfx+y2/UHDg1m2tBagaaZ9xTlsJo8nEZDw7EhTGFKmIPqNll
# DATA OmcuMjdvkRtyj3i+h/6S7eq5pUmHSu2+uW/BqpLj2XSGSzUEa2GRoAO21SvJ63Vsq1prIHS7Yg89KcBjjdJ4KoEm+ZFa3PtKXp6q
# DATA az118bR7nqhWh8QLugPEWUmKMQj8mnZ0n6Fb8pLDii8s22qy17ze4k1eA0Pb1+ECa+UMOg/0KqVMhJYG8WNt2bmtiN3y2u3lO2v7
# DATA t+803/6u+r8fBLA1Kfd0C1bzQwh9Vu0xCXfe7WnC0TQTC94zyMI2gT4Ou4M94OsIPwbiKuaGBwe/GvL7LAuA9VJhEgRffDMSRQoZ
# DATA CzeNcS7SPvc63WkaiGkH+u06wbb7cye+Fdmd+whTZFvgZ6nMHzkTxLQFYRY1LpUly2pNnw8gqhlnbfRD8l0oTrq90RlEPRdiGLaa
# DATA q5DvMWh2jkaDpjgLLHKh1pVBwEj7LNws9HdK6sJ0k3UdNw+xxDXba/K/wJ9P1MKB3qkmhqI1fXaAj/UTLCmH6hUvClvURUrRfdOs
# DATA j+czyPTl3he0wptLH+hayP+TRumIyVB7JFq4WqNt+mbVkF56HJut2c6a24LuqXsa6BqSuTkDoI/vomyjbvtUAn7dub1Inx/rvhp9
# DATA rCOqSjGVg9LUnyiqTnJOzu2STj5KNEQ4RYGpIFiqeM+2R0m4haVmV2aUFFK/A9FUrtW2sqxwiOuo95p4ZA1EyBXqVI28qf48WF5r
# DATA +/uk8tqwdq9+7y7cG1Rz2SILI7EDSI2r9X3dpDgBMxHsCNIZcyK60GuaJzBcnhSrwH2HAc+zw/D6VjeczfhaYv5WvomBbWbYy3s8
# DATA mu8kD8zSJEooUptliipK7cGY5M/VGM5Ocqr/FDU3yIG7gDsHzlogwfCFHO+PRIn6+aCHUqZzZbMHJyQrLuVAaqpHa/llPcbAyjhX
# DATA 2xBFRr2nXjkkid/oeSErgt5m4H8LUo1+ixD8/n0bJx8vrQZPPsq+1zH33A3JoUy9skhgtrN1q8npPxsiO7oo1MzSTnBVG4WTnb4g
# DATA fxhECTSHJ8rEERD4Um4o4Hi2h9GP2ki0dLdsQJomPx1otNYd952rtyaT6rnW6tZQ+wTBshB5g2bmlcPzZb13ME7HoQkgkpkAwu5x
# DATA DoYxayaQ4EXW9CmDM4yV1MlWamFeaChqWdQe7BCPoXGY+CzAZVJHS8deFahnRnkR7Dto2TloU2aXOs6l5dGj4+MiF2ry1XqyRl4Q
# DATA bqUa02/uXH1ANba05pB+IkjYH6JwZ95Q9S5jQxk3DmSFrwio9yDFX27ebucFbm78IgyOgYJWhYNIU5BZZjGqitPPzgca+Vhd5tAQ
# DATA jSt0n7SB+mE3QcDQRN27+6Ne6sWWgrs5Ix4fcG/aYZh1qHLKCKbRNxOV9/vhjIwlOYti1DSGtxYInQh9MJnEvaDefAherrVYP7L7
# DATA NBf67gI/nBUFmQJLICwALonb50MlFH/hs0JnQqCbopr3Y7WUqVO0O6UeNq2R5fyi3htB9+KVbmAVfAcFpXcOxinWaWB4h4Pqz/5N
# DATA y9SyhuS44ME19WnljdukPlw6FAOLaKBExoq0umQM2CT/0tl0PJuWZTgvsyeTN4zpMmoDYA0OwZas6jkcgTcN1MaDtGVbkcYVXRsN
# DATA nmvDnynLGDGETF4wxCU6/2swunriA8j0j8X3clDoAj08r4m3ihdA/dkiKlU1LnWDT8BOcA4XGWcCdDRl0Tg6UR2qCSIrusbbqQW+
# DATA EjR+etIx3g5S8hXFHI4E9nfhbkPY1g+e7O131h9vdvZ3vrexDcR1FxDjj2BdwCJB5uHEpOjWKuKWU9Wj9d0ffLi+3Xmyt7ELyXpR
# DATA g8c6025PCU+qBuPSIxIJGzE+Xt3j9b29T3d2H8rq9CfQJzE5xqmAfxqWARKa4RnYlxUsao4Fqyf0n/JO1zStXbJVHvkryASAh9Ch
# DATA iogv4NW/wIByqwCLMq4+ixLL9AnA01j2fJD2PUlDXkZgG1r5p9XSruf0RQcrtIIP1Z/NVwPT51Te3qjwvEA9YkSp3QYwVldM0Pdu
# DATA sYmxf8h6McOoRWGrk6WyYGHhwIqsmk1hGxVRvePuORhq61K161pfIpPDD62+U7th6zuZulvAtcy3+lLYkLu6JOOJB3XdJyH7h3gh
# DATA pjIpf2koRX1p0YVMldnCvFdQApxKgvIjS3+vf3ycI3Qf3QjuY6MjNWfAS5TE63Fj9NdnZnuRclfwWPDcp3ry1UP9p4yzakaHe5kF
# DATA wajuMNyYVO07Xk/AgaPUjRyrw01lu+wdcF+ggHCIvItZ25J5TuduD7XuUdtQmETTtKaXpQxagrVbtkwnIqXew6ThH+oJbtRHmCPT
# DATA 37mXWqkHdqVjFhSayYUVMi5BOuz2ztVDdYPFYOPZwU29IDcpp9pMw41Aca3bpYw4R0o8oU/nfAaKOsW2pwU3T93PLlPZRVTeoFcg
# DATA kw3KwKOqaBrDv5+dF44L1jWPhj2e5KoHz06mxm4uOaK6r5Pw3Eh20fKR2GVw44t6k/OOEnr84I70oVo99dxEiJJhnshgeHRczAcT
# DATA +3OuCCuMmZw60wfStRiN+dMTdUigax/gTk/UB8Dm0L5wDgprv1sPYIMOyscLwYWiMyx9gGKetcOgwm6jUpQXXD+gacRfNgMVQqbw
# DATA usuLGhIDsIFSKjMmE+372owdIYvldN2il1bTWutSG0EmjV7qSt2tPAmqRHigw2opclAN0zJ3b8Zb+06ybn2TwL6i5N/BSLFb1jEl
# DATA BqSHPNDRkRgAbIZHfUCeR2j+5FAJqL3BOd0BG9GGnFj915/i+DTra6/mXvy6inmVH+UHPF7SZkMcfB/29ySH8zc253w6svMRBXqA
# DATA rW6sIGlb84RwTJTKdvGu66rtmamsPOYyN59169u+YkOKrZhhI9nR/NqBTIvtvRImqQfAZ7wdZZcsC0fYo+DeEQbHylBmcdRUKTfc
# DATA +2T99tv39p482kO/Fsqmx2EQjeKkq17Wxh5a8Un+otd/BscT1TwJMo8xpWJVv58OUzIHoQSM+nhxc3s2GB3W0ltM+rPM5aFEkXvM
# DATA xXiabvIWutkGVic5oyxknlMx7dbmlKGHUMByHX8t5jK67gR11mT+up+I6Ua9UoFNz9RjsL6z6MV8Skl+dExHPTxUaRSW4FqIBGGQ
# DATA NcpD4FCb+rAA9yPFBdmJflPSinuVWqgl0hws2gBeXZbh6qKBDtBzjkPPW2vqhh5rBKW0ECpA+n5p3aGtTLwu644ST5YJ5C8WcR7r
# DATA yTmaCcqj24MP9E1omW9CVV/rePNoqDnstDXUkrt3QHj09uqqkB902Lid7Gay9v/+5H95G/wA6b5pbIqRO53JjsQRunMjZecFsF7x
# DATA LiKiXNF9+N/t7Ww/REj10qsKEZzr3TjMU0NkMI8LSZUoX4Lehrz0GsLMJQgANq+kYUDrVVW0OBxKNZuVB+Wu/fcQu+pn4/n24z/f
# DATA WXvn7ttu/Ofa2trdd/41/vP3G/+5czZMRkMlTE8R3auXJ89m3UkvQXvF/eSLPB9jlBMcMMVDEOwB/VLOrQ/Uc3UgoXg0EhRveJzJ
# DATA ToRw8hMCjDBxmeooDkf6R3/MeS5fPzL0ZJC/sD9m0/7A/Jp2TaynTfpk4kjz0zGQiqWlfXAxTHRmUdATEw4izla6tLuzs6819QQA
# DATA bMotI6SiQU3Jlh5ufLT+ZGu/s/Pp9sZuh79MV0bjqf0oXXqyvenVWCBR6vG/ZQ00NCRatvRgZ3t/d2er83h3B1Al3dpmx2crMqlk
# DATA o+fXCEs0GUGP9zb3N65bS0EC+4OtzY3t/Wt3ZdCnkMBH6591oILOh5/vb+yBU6QNlDEv4bkSoXEKO/sbn+H8punBk2F/2l56KKQ5
# DATA q/THrc/aLFzTJQTDbQ3z6dlo8gXIBw32COpBlouJnuclyiXVOlWyTB8N2Fxu6YBTeraXgGe21IURslEubbzIj/bA7bBlziSfx6Rq
# DATA 46xgrxTt1vDES+RSid0ETtVSMs/SwSZhO7eXPu0Cr/vwPNIxNRd6STc+2vwMZufAzsQ2zATGOrafQn7oASSc0Y8UMz2EFX06lEIx
# DATA YU/0aBJNCThBRSvVS7/++DG05DX0AFe2SO0G4S4dpwcX9stLty+0H5L9B4/jHeF4XC5GZgvbIWvkuxVmhMOoMgc+l5wjYpnkUPbg
# DATA EDSgZlzFUXcMPqwdkrnpYUXKYWod/ysT0ulbCu9AJ7rFuJoaGtnojztOScyq1zcZ/ZbckBK4WfdfDHIEFFpNMA0AvugXHdwwR91i
# DATA 6j6eYdpevEH5tzUJXrmecLEjDvndfAz1qPkb5lPpapQ65lcQCqmtzOTpVEsLxkxViQmgJ9RXPVB6R3q67ml/gK7A/fE9jGJMmymZ
# DATA /S2Ka3+cyjaP1UEgu3wf+naBNP4yubhYSjDNPMuW8BsvQSA1gprqZDTScqcSKUcT8KFaXltV9xCw4p7jfhtP76uv+kenY/o0V9eh
# DATA ZR399cOZejxWNx4u8vxedaHLS90j+E0d6veP8e5/czC6yS2qpxc0D5dJAfsiucDRX9r3vcloLOs7ptjhkjHqt9WjVLWp/wOioheO
# DATA 0gTj1NYms0GujXHCoASHKB0eTyn2hcKP8QMC4cvhAa6HPp3uNtY1NWgpMfAPE0uUVVukbkXiQ3837xLQg9bLdYfkvYpJqxNVN1Wn
# DATA QYG6w4IuihAvcpz2cvSECLfVU8KejnUcjyDt0BSUOzhl5nanh7N8hP89xv+mTKhE+1n4RUVZzjB2pC6LZ/1hb3RWgxBY/tt4C64j
# DATA PeqZUatekjfy0WAEDvzoLahG9SCfKNEQCQbIkRBPnjC5TI4m6jqdc7JympfXXn4sGl1Cysn6GnvgevtAUBU1bdujZHQGfnskS/fB
# DATA LI1sGTS6ik+Q3Vlz9kIRvz5g0gFUWcMSaiVhdCfopfpHT4tb9vyrH08vQC+Dk6AusIpfgF6n8UhJlZtbm9sbpck3Y1NT4GR7k57i
# DATA zmD8yLlzxmoPsYNiTpMikubJWF3m8cgmlLmGJwptLGBL1xgRREvQjjot6GAkOltWQwK/lm36mouABkk0EvLFExTfDFbRQaKC8LrD
# DATA Et795HjQfVZo1nxfEbynIhCe6lULnMOdY+ZzE+IT06Nx0sMrxb+1jREFlXVl4SEmgoLBgHT25ixWClsjfRfjMy/T+PGJLpRsVM3S
# DATA 9VrkOYI/194+pT5oYiNheVlEYWckgLYzrlbo0F3lXSWljd38eEbh5QmX16ERvTre3kaTLvpQ6Ztc4/QLuD2NQTnewqbIWwqjUpVI
# DATA 1EobuBeXY/DEHurecc+i7UHdHtoetEZjJtHNvDVuT6aDNBNOCRPIa8tYaGKElRmcOydwVJAvPOcwNN95phxVjPOU2hI6FydiO1Ja
# DATA 9g4gTNQQZaQzL080ytUosr+7Wr+w31ymQSpnnZthIqp25EB5L3mLa35L3Y7VAXpqUrhjRzn7oOwi9711jQtqPblVNUTgOYouyF5r
# DATA z47+cOqEpdoi8Ove22/febtqB2tPCrpeCcdJ1XPw60JtRePspK84QaqeuVHQ6kFpomWajMCnTz+nfR+85uAPrwi6/UW+BkJcy9Q/
# DATA nZkaww1EqVJXzFz9mlMeoy7/MFkdrd6+XTU/T4bg7p08+ejTRKyjrleGl1BDOoWnUHXn0y6DrehC1A2ff8HTxl5nc2934+Oa/kr3
# DATA FUcjH5YM2P8uHONrjJODwOxA0EYIV09KY+pPAvmaOIOGfhl7xNptL9NpWR01HX7mWr7daBr1TaHuvnlNHGKUZ9PaB01FGrIPDlaX
# DATA v9u+WKu/fckHus5DyiqpPEwKdwvzC8yGp3zRJ3txESPWTHroKHrRqcSJqMb6Veiel2gCeKY6ggQzDtxuNtYZwWIKlbT0a8gWscBX
# DATA aLO3SxEHFrLVitTeVoxYtC0OncS9wBxjESB9p4Nh5ypP6jcwgtJRxL0UvJ3Bm/MNrblMJsDKVZNDF+7pdeJ31+RjRl0Ld4HT0fPc
# DATA YWDX5SYMidu0JKJCCaMFAfY/wBBaeJSF1lFwEKB38Ou2djZHJjuO8Vb8amxYqnV2oFoWYbGonuRpos9C9vHfD7c0A41zELOe6gLW
# DATA 0WtaxQf+W2Oo/jtkau8DT7sCq41P0jxWK6zoivEh+I4TVfrUV6c/oGaeelpsfuqosB/jUrAlogYMs7t8vL78UaO50n4r00rsmuWk
# DATA irfW7a/sg8xnrf6qYC/nzlE4OZWs199JmjpgYwdrbQ/XCOgTCRb2oxstpi1wwScKctodE2YTVXO7raN76+DFhF94p3/x0RzmgxG4
# DATA z09HqiOj6Qm636OWRrr8K5obs1owrbUQh+rebwIBIuTXYRy3agcRxtYWM6MTMEpmB+bO1Eb5p9MR8sLheWpYkfpvJlAX0UwkD+5c
# DATA 5ovDYF7Eo3DTFs/h7h6n5fBMHXz0jTFeM25nHGZnxYVDGl8gncyTrsLqS6ZqrvThxnKjSU9e5825QNN7cEqaS1fukTfHYGFTM3d5
# DATA VaLERgVjT4P7eZ2dGOHAqts9SzJZJu7u2dIVF9JuxoUSOOnt7olbkVlmCWyQd4ezcWeMGWcJUVI7TLrqDfXO5HGXObIoiJK0Vd3D
# DATA YjSYqeklYIJGg41PpGCaFhVM+1gzJO4RftWEaZ6eXAqkD5NyHKE9bk3AF7rIKW8XSwxFRlqidkUAEWLJtWxtjYHHvHmeITfn9mj6
# DATA EXh8RFy6A9gOBiRCfr+1/b0atGN4/RwCHUwBC1lqFkw/LyU8B8pYJkDSzgyeDlDSTexiyh6aXrGwAabP4MQ6XTfiho5VqoWtYXSD
# DATA 7BKFOziVmLn5/v5nWRZv1q/CkaEebu66cxqvhOKwvYpqgTTm1ATTpR8glYKRrcmnLFy57hdZduV1Rc4rFye2wnxcYWq9s4rgqnRW
# DATA Kczd65BzYIMDHuED8XQt2AAnY9nZ3vrcT8dif29/CMlTHPpUcW58YNOqLC6Tw5himQ8vfIOnFjkL/Gc4qmXV8nfpioujkER3/qK7
# DATA I4JdttiO8IidQEc2kneNQsEdHF0OLYei2cLNP5A70cDjej3ghcKrRQ99WtVteXq8/K4FvOTNdXTSH/QmvGl4/1VyFsuSJQcJxTHu
# DATA AkeI6mYsjp/eOwUenwm1jz63in87yD3AOzAJOvCN4K0EIeZGMgCiM85UZWEczqzuq4lUF4NzZ1mLyLqawWiOij1ruFkXg0nEL+Qs
# DATA 0ld81T4egYysL+YFM+9Im5PchHXib2exdQlfPFCCjI8si1oKBnEqsQIQ1shVDACG+1sTgJPHwe0WWkBrsQ0HDoXxDcdnyiGm6H64
# DATA Qng7uQ5fWbt35927Fh4APgvEfZ+WQefG3f6kwLzWRQxeV2DKM0hPXWOyDDGILtyWDNdDVSywEwUGB5mUKV09xqf62lcCWQKIHwcA
# DATA K4BYMpiWuZuRmPy+RoeQ86GDQ++A10wL/3SOuITroSzsCNmzyK4Qo/AdptQj3hTobECifw3+nnQg9Zbdr2icN8+rmiVBf6CGoXYi
# DATA e2oVyfIyfk2ZLxm64YzSAYApz9l+eKhFJxpWMg52pcWxyJxJ9jb5khAvHROESMGOLe5i/1CJBD+DzZo67l9aRYG16CSc7cygGk27
# DATA RycdxqEUI0L1LKz5deZ3l6rj2itnONw73C569mVxE0x6QGhm7QOLarZav3f7MvW7Xb3teNj6G2/R38CCk3LlCONkqdoV8ipI1R/c
# DATA Ku0JFIkgOgsKY6Sd6lqjOElDac7o7BwSRzU4VI1FtSfDvolXCYKM9VJxB3SAUK8pdWAEll8aA12mKxGlIIk76MypKOm38FkNfO8V
# DATA qypkpJbuBOmkFu+g7lAN+DxWj8fkDsL+wM+D5m3EczpIvViBw25x8nTIjkLJcj57OkS0IIeWwkakakBFh5iqIJ8AZGl+lKRms5oy
# DATA MC4qAZqBLJLJksYSnVgIEoZbTcvUd/B2U2P9ORsCkUrQIgERAKw85M9t1eoV0TIqBP/VhUCRUfRfsGPveDY8ms4obPjopDspWun9
# DATA P/zxe+/XstSrDUws07wYgx8ktqqqhzq8UtBKjuDT6KLu3FTBP6uGxRg2CYfCdhL/1HM32m+lnE4mejks+R9+4Czbdxhf8d+gFoMw
# DATA ZuD3f3B+L1o/dHg0AZmrC3miYEDvQZoLVGroZ6biDJ8zmCI/K/ybZuk28bYKH3RL4q6409ivkficoVPq2jAoVvglnhT+25Ju6jae
# DATA qpY6Vfy+zuTLCXi1zZELEqIo+rEB6NS2mSLtr2lSODs+6+iwAET1MMmpTXfpKfiB+T3we4oWOexAhpSA/r7afIH8Q8l5MKJyGX5z
# DATA ELXuM/y7DNddIOHUO3XEpqVF0dMUy2qwQg0kHZtWGtSwl8MsihHRlemkj9558PY9fMubq+nC4+F8YLE27EAaFKl04NO3wBYpP8d3
# DATA 8jMoguuOnx44NfrQc1S+ldyuUI6bMevbi1NjFq9wTS9wBTOEdSbGU+0E7bEaD5OPhBkHnU03E+cmhpMQewAUFCS9qEI2g804rt3B
# DATA BGPmvIPutRO3W9QP9Rwjw0wi5rMJzNoEV0nzRVyY4DKPJ0aL6FLi64775PTV/OaE36mig18oMd5WHhNuzal1SketFUGpUC72UUfV
# DATA gn08I49/I0yYxgFtExmOAFk3FYdBbXFcUwCoJyDcZ9GGADCWBX0jHPuhcRq5hhfF3AjwGPrzEr21Xrsr3SGg+KgbZp9w4vCyrjuU
# DATA su3kMboW6JQbMmWy9o+gG4dTPEAqloI/uYUggKYGamTnifet74SjsRhnFFbguUnor4VrBqyerXCeJVUkz4B5TpwxOKo5uTwO4FeN
# DATA mqLUQ7qQRgg3vUSVdaQgaCoDvfOcLaxXyoK8keE+OoiyMcRy72CzJBsySaKtxEsBMGBKuJFHCNq9bzs0IrSbdClaZy1WaVp5/JF7
# DATA lAhm7nY3fWQgBj7L4hBhN+nEX5Hu/N7mrXQLyCU2OcmQT9DFuzhSMolWtCyFvYxPnUuZMJD6PthqmWyAw8Rw5G0vT71I1thCcx3h
# DATA YKxD/U5HzwHGwGh+CTtFPAD/Rf/SK0N26+AUoy++Y8Iia7kKTsFssAfQV2C8WeYoXlzgZNtXo6HpT0tM5yYH6wjtttD7Gi8WcsNQ
# DATA v4NN1A6VqO33TieZVBfHukNyzOiQYgBoJM5MK+LhqYtCAnpMyJSxnhx/kM7R7XFAc2hdtEjmzXhtnpdillUKfLjEJlkJO4ez54rY
# DATA 1mbEWrCB71Z0WsJeX8ArpqEeLVwmjpj1NpMbvC22k5Ew+wyLFfeZcPgeJ+DA/NH7R2M6FYhGHjiKGuqvu9VK3DDhxTwPYlhW3uL5
# DATA I7TLZ2OQs2whjCtv6SjAObZ2mspi+co10/Z2cF/yl8aN8Y+sDX93lcVxCFa4NL6Pl69AdcHhaIN2bP9raYl7XIkjSjpXz3CcXsFZ
# DATA ZW5t4ZZibzTeWXGnlnDP6gG3gklYZEP661oLPMHY1SfmCFbmr3bNLex5zkX2MM32yvytbCwrNF4NlVb4bHHQHZayRM0z64IVLsBP
# DATA l3RUlp8NTXCd4KbADQVNOnY3YwSGew/b2iajcR/ZHKBQNECthtBMNfypUdsaPZnJB9wWFOMJauW6pAdu3O90kg+658uO0+gyOI02
# DATA AKk0JdeghgvWJ31CE+6EcWGe5/EDrpHawbPc4YgRCny0Av6z1h/b1JKgqEobKUoD6gfaBcecEn4ceCjFtHplrkm2NryC6H6ACxWE
# DATA 2ahbxV30aBjDn6iEohIi72WDAkuzedOCq6BGy6bVY16Wi/74sgHxlUth9mCHpGPxenJ39bv35JCN4HacGmSRp0ODJvJ4VDCiSAHK
# DATA FtVQsnxcjSji9ksS2hBNwZ8wRdXueagK2mcPSPykIiK29kETg2J/zPACWYBaYCOJ1KpfJiEDUNXbiNq7d+9wKG3C+vTk5uRo+air
# DATA qlDD9WpbVsVvOpQb7LWKNj/vTvpdXI3a3HBetU24qzwvl4nbnyqedZweTZnqYK4ZNv9TFsrKkaiVCruPqTo7di/BKdLXad7u+qV/
# DATA E3fIBwRppYw+ALQpu1iro91QZ4T2m7QTFtkcd0lhOkbpu/I4OT1stbzlcHL3yGbdQ+hPgmNr6UcdyPB8Se6MHXEqCgN6iwaE7yum
# DATA eECV4BEKJdeKnkYYLPhEnXYnwEfBUZ3oB3J75AtmjzVhZ/laquJETfIRgRMc5gY5Nr3C9eJYiQvQJPHGKjsi9UdtQx2jOuwH5AsY
# DATA nO9CQuWIFyIik/BOwlnlnsD7TKRwhM9KrpOuiALQTokvnJTZaU/ywdixYzueMNagonvP5cuUHTV67xrQooBrT4ffAOIaEAMoHOyy
# DATA m9WYZaozaN2gwUUruAKqmVNbFjs4vFQl07zgPZg6u8AaR9sUTk6ONFoq5C0t/VsPqE4KqYPRkYEnYMC446PhdEB2ffWyw56oun14
# DATA loYeW6aoSWoS+qSaMuyY+mB3Y31f+6HuPvx0d56PKlhR7mkrihsL4fmU2vZ/3w6lrnfvVT1LYcoAiljPnHRDxHVqHOMKSrdbeg7z
# DATA 1dn4zBY/B/+xOPICgDmAidKZtriOr0NRGToCo3AdiPTTqGX4GuGb5Rg2HGSkD46Iri6a2FIf4rwMkfGuKHUtFcV6XBm4ews+lHKX
# DATA umqYqBiaMkXxKQarFjO/tSi5mr3TtVav44SlXYCrvK+ubdZbqjB/SD2bUL4a6+JS8Mq/vl7FQ+4KGnm2qm6PpL9hqIUPxYz7NmLj
# DATA i74itqGTpYP806lXX97h1u+vcRZOWtl58l247iesyTkIhjYKrQ5mCLBTqW/tLOrmgB/XbV6Jxe3H/mbt+f4VEjned0ap1o1Yr/AY
# DATA f5q3eao3UMUeqZrIyr3wmpNYPpHlkxnpRRnr93dlyXy7UZWFjdoJKfXCEGPXI8/cE1QvlQV3DmspgcceTQdImfuFxlxbVgIdKhfn
# DATA w8oK4Uzg/KXpdQ6q1HuBT3QDdJtf5OdFTXLIGMcojS2NDLOrmh8uq3sV5GdxG7dxUqoHtXm6urrXoWhaFZt2YXKKarSlSLYUxk4v
# DATA SVUhkwA1EBRZ3+hr+Kuxsb2zsb1fT8yv/Y1Hj/c/Nw82Ptvc26/KP1JOKukAeIZZWkBF7ilQ2vjWECKbQVjX+XdcCspYgwBvp4OL
# DATA JQuvGzAM0tETA7Annx8E+EwCpLUCk+L3gNykmgSJPwCLwHuIg6tTaYug4gFmBIrV3ispXc+B0iEZmVbVz8eItVIOSZsm0ssgaRyR
# DATA n/dHs6ITiYuIXrckfAKqd+OlzOSgapEDRpztgYgMsvEyk5UwfvGXjmXZebUkAIMsVlnABt3XrQSN07HeeFZqd8q0g1fsQ+vpBYlh
# DATA hNc9noTFPkq0XxZ944waVHGBNOs5otGZbrkAvM4QXhPAE8g42mACXUA9icYjAR1uB3YSrMYFNyiHDlzgNAgAkBHGp11QIDZlmPeA
# DATA tmTQnsXQCvunnVYpiYg1ggawOj48gbM/fa2IX1scTcipwocBiMw9boxOB50kOu6JDWTICzb3No0Z0vqNNBOJn+UezabbK/Xa7t6m
# DATA 2LaXcRwvFLCcY+hODZuinfPXjuiD/cPYkieGQNPCc+b5LGTRpr1C7eDMhkVKVsY5Akhfe7PTMVs2M389Se1qFKzXkYfCkuQO8zpi
# DATA IcE/S1/8CHZDIEZ5O1yIUIH+xVVNGEsHAss2MKgwhjDGB6wyZ97CEme1NV0gb8gu+rcSOWl6wzC4r9ywpbjRvglCDf8A6Wb5ACsv
# DATA BPMWPELXF91xJZ9KeDQnNRdm4bpWfi587+V6IgRsJ0EViqY0aNx3PH4l8SI6idZJpUytestE+1C3BS7ny+yITt8B10zrItLB/EBF
# DATA IYZS9aeiEQPd1q7o9jI3WlkECeXymJz3wrxdq3M/XtZkNZ7/ylaFwndVbeq27ncEMnXFC/eHaOYIPqhqIFDZlU2bE8Koc3dR2VgC
# DATA L0y1pSHdW2ZBQ0UNSkeURhlFpLIgQAfQDAT4Znm2qXSXRTYvS0KkX3InyqykdBOSIcGUOt4KfK7IFGAJcaCPFfvCIfl98Y6BxNdw
# DATA omi9npgs1BSYukBjcAN2DySfUzeGJ1xDLER+oW4fnOgB+q5SVTpPiTZfkfZGlGkRVZbe3g3nwlByTwjjNbLX9Ap0546R2Q5W216S
# DATA NyeWASUtbAnZ2Kqp0NoB4ltGt8M/Y2q56h3rUV6L7lN5LY1jLfumP8ibcNx/AQFKqsfLtKgCkOf5qN8r0Dy1gibrieL8hSK3k1Fh
# DATA MwVMikapMuFbuODrZq+sfrh232A+hMHTsZkuavR0jJweug5UVIbXLs2BDI4WNwRGdhIJD3Gf2gOCtwD51ABd1GIbmBmg1k8d6+LW
# DATA dgQx1/a2aA4dKtUsEwrOg8GUDc6Rq0wzn1moYxd1eM4BihPJK2mFfBJqEogLelYJ+mCUGz7DExoODJZyKBUrVisJXXMR2qvdY6+d
# DATA Zk1WVm3wFbMEBSXKdzmqsqckcL226/GgtApsw2h561n7enfa6JZDqdnbaCITQLDz3R2OyrrINg9mdFEW8OY2e2WGdjri/mq9kcHO
# DATA R1Usm+vSeKFoR8o1o9kCFooS8kM3tTdNdzztBQn5XoBDxTZF+bTs4uftHZl8KWAqpooFEvtyLt95+V9h/b6h3K9z87+urd6+t+rn
# DATA f129/c7df83/+m38z0/Kqn8X06vlZz2Cm3kRzdbK6evNz+np4Ip5W+vJ49kkfwx4KyVpXPMjxXaLaOrWc/MYkmarM/NgfX99a+fj
# DATA zuP1/U80S7a6bWvjTc3Z6CgW3R2MnpFTIvie6Tp0stHbnGlUJhx9tL69+dHG3r7NSAqer/gKbLJb6/T0Hj3CIEGdo/Te3TCfKaTk
# DATA ELWjHXdz+2PzjXrvvtAf3rsb6Zwp9XDjMU7Du0t7+6pHne31R+gZ2jApcIgyLv27nSe72+tbkQLLIn8cF0bxOFIV+TnubjzY2Hy8
# DATA bwrYmg67R1/MxlzJztbDzt7+kw/Bnpa+d6M3wk2GG+j99+C/yaA7fNa6mQ9vvv8eAL4jZkyRT1s3EZJRPcWosfc5KOK9Ffr53lg/
# DATA ATHausy+tzJ+/70VrB5CHjYfbmzvb360ubFL8TRHo9NxH0g/QmlpHC2E0br7zuXTH6it8cnGZ5Gyx4jBfu8uldnf+d7GdmmpO7ep
# DATA 1MZn+xvbe5s723toUmlArzAE5qgo8N8f0j/F82f47/TFlB+jAJU2XnD5s/xQHdX+seKK6aXa/UeDrrpL7qnJpquXvYUZpWqhY646
# DATA IWyfD9k3F66vGqqP1VymN+nDJ4+3Nh/ARoSs8Z3vbXzuGBDiwHwuKB/3HWaCEECbUTOa0DwQXt/h+TTwK2FgxCjcpxcPtgD+X0cA
# DATA ALJ0VZNIYyz4wsgf5uLpbn40w/gJznsfuoYE87i5/f31rc2HOIvqDoSUFb/R04MkzkOv9MAlbLbYzMm1AZgQjHGpfq29ixf/9OlT
# DATA jKPCFxUde7K9t/7RRmd9b29jH0lwmjlY2pLQy/RoIH7HIbXhckcYpzc0uqZGwjAg2wCH8bYPTAVx4DGgvPXlH2isPPNnp4EH/btv
# DATA I15edzKNwmjBC5iEC4phaTTSSwqdm0wFsFkjjX7sdaP2QVOx2h+PJ8Mfd2cvfjycDX6s6MXBmurWjwfjKf6RqUJPG41b2QfcK8z2
# DATA uBnKzsfcCxd6PDNxfcXs+Lj/Qm3fsxwSlPDN1xKh7BorGsEo7fRGKJJeed85y8p77/3k9tt3FjgCD3cerW9uxxJBGWKGNTYmkBd5
# DATA jOujVosOe7837Kqf+ux3i6N+X/3miSqDDLzKCdXdk2dUYvJx7mMarkZ0qcB3VFtCsqZ7a5f6De4Sxeqk9r48Fg0mG8pa0q1TbDTS
# DATA LMuuOvFRGg1KvwAH2fHeegMA+3qTwwXJ1NRQO+1kNFlgXxN6g93W/38H3IfpUBfu7lSRTXgBRscpib/wrH+oprLAGzsobl/cXV2d
# DATA w7JxgvY+f7S1uf091+U0jodfjV0/pzG5KOvbD5R4vbPrNlobFeSZCfdhxGgkHX55k1F/u0qk/yoE/0Vm69PdTXSBKhmCnbeWmDfh
# DATA kFqg28rrzyZ2Zntnv6M+3Hig+vH5lTuCpvrrpxJYuIeqvidb67t43SnNBtAhCwZRFIxRwLZjSTsk7bEqzOBwm6PNYZ235BFvZ0Gm
# DATA Y3uW42rBzmn3i9zmYLApIxDL7u23nW7bP8uPFVI022pA1rBRHKtoyg44NoduD2nc0InSKUV7SocmxcLN02/PDW9S6liDEyssUO6w
# DATA Qw8adcztauOJ56zB1FX1pnPca1GLgSbXDiTipV2W+YEbiaR/MMcnNDtV9KNSuQvmKcoFLKPQ3EmpdH2qDEOzu0KeAN4Afi6N8oMj
# DATA /HQoE3bLmx3NaEbgz2enhdhL8PrDze11RYLgZcxO1xE5OLC5TGTDULJb3j2NID6b6EUqsWBODA26LIiXfeSGJtrn87Jd+HQN9Ttb
# DATA m48298P8FtzbsgwX3eNpPpk7ulgeDPQ3t33uD0d1bwjy9ylEoXSGBApdw1bNV+YXfWR+mm8qhCsc/4NP1rc/3ngYptYoCa91SEzT
# DATA 28QmXbdjqtbCwA0jDDTd2E3XciqMd/ENXX3cl6rpBxFnvXnD+0jslgbZHlGMPVhregixOluGbQMugFi5oTuxkN1KqhClgthSTHSt
# DATA DA3WipZrSlJlSR2uIkzREtvOXTlSN6A5kdT0b4T9VeQbEu1m84OMSujz1ax6c7dHaIyTR9idb/Emwk7pnAV8M8rFeU1Ay6Z18rWY
# DATA em/cPYcywK0IC02o/J0Q3UCXX52waZF7PVE2rvPR5t7e5vbH4e3e6S4jkrV0v31Vo4VGeTohxH0XpkaDg6e6WdD6we+AxWFDEo+C
# DATA UbC1noULuCD8lHYTXyAWDT8F/jeHy2lNgDMnD9W/EhVfFZ90B5gcGNo4EODcBrufgY4A7AQNoWCgIh/NGn/P5zLNn3cHaVYBmWur
# DATA aQDeYx2rejDC1wSii1FhXrGGm9RHcds3MHTgbzwWHkUHuu+37WVIHU9q8CHB89Jnb6Avky64lUDFRvclFd1xdfXe+XDafRHVUis+
# DATA rKbx6grrSB8jmjFUjHXPMoaCcI7womdTCl4sdJHRACouUU2SZh9z9OCpyKcsXN0AK01xdJKfdrUbd0HKX9xNUOhAv2/7cYbuW+9g
# DATA LTRTWoQanRVsrjjgPrRLRgJFBXC0o9yHd6jbd2yV1+xSxGCk6se7tWrGxcsJ++hNtnrCc93vYWAZGPTI3d54+iMQIsQI4/wHXCts
# DATA 4wAqa7sKZ2v8k0pWXRaLmV9WQxprT6trvTbBiOXl6+GnDVJDG0Ru/Rw2+2n3Rf90dlqWYkPm0/BSafCEc03GbKcrBD1mzUzn2ir4
# DATA 69S8Wb1zbzVrZ9k1iI0MrWaYRZw9WqYqgHOOvTebAF7f0fuUIsH1RrUW9Kv0ED9wQr8HPQTTg+3mRoSTvCICiQhKKBpKRPY1F1FR
# DATA j1A9bBwp+QuagqDBoW6UxyeGz43ZjZI+fbG6igpu3Q/eJfzTJ97ZHLCcq0+Qhk28uCD9/uWl0x0t2OMohc0LDdjZojI9Vd1RhOfB
# DATA xic7Ww83djuAe7rx2b7XE5o5CO2oefPqKoVTzH5BvdDmLdqKMKl3V+/GX0Wpx0XaPRzNpsYmj79WRAOXjT6m7snRJYK36UKazt2N
# DATA f/9EXS4fKkn14409Kz460DgF704PMQEczgDZGs2hKC+bWFOzfd0n+j4y9MyuuG21kpOsCbZOuEk30oVGA+K2WretrU0wIoaGfENB
# DATA 20QQSg1FnqyvM2BeKBLWNFRNEzVytavgD9ml5ELebYIEPXWe21Ydhq5+xIzQfhn4QsCENfURsNK6OCJ1dFvRcJNUTT3549loyh60
# DATA mSENwaGxYem5gD2soEuMSixJrKZSnCuH94qxps4nG66rOhsE9VwRf56dVlVY/f015LjdjW2gC1KMi+0dWj704zLzruZCLdFU66/p
# DATA Mch/bJ/mZZYylbdNDIIE16QJhyvTRMxX39ve+XSbKKuWrNzOi/1WHOjq22brGdPp+fBIKsKErqsV0XUtpqP41tTfgeYCFUkwpJjC
# DATA IarfrlLayKhaEtkDpc0VtNmf7srBOqEmG5892PrG1dys+oEQlRJlNyt/adh4IfFfHQ9mxYmL6FS1XVwLhKdb9lVRZu0CHTQvB9GC
# DATA nuP2wbu9Jlz92e8jHxaKG3XQ1aLFmSCAonUA/Yfz7RW52lFdteRFq5bWgcA300ynhcqCGyz3Q31w2j/iqZWdKdkFcPpGky5mkscT
# DATA IJxDhfsjTvsyIOSCh2kD/nNXMZKTnLOL8XY0tdX9GYmogiu0eIsf5TkqR147za5E/8Kky/EI9tjXTCYExSgmRx2HDqhDWUw7JaTB
# DATA UraGfBXQACa+1GaJsZXj8005sxP4RdSQ4Ez4mzNtGjzDSpOm6BjPXlwFqk4a3CNNLl+O6aRRUBhXkE8cHpfnEzd2kEl+pO6QAgp/
# DATA Opqifo6CMAE3lZPscUPqViiy6PH7pnujmkCA+BhJLhdojEfjWuZteF3WDSpyWJJjr1mAjDkrSPWXHphS/kfffaMckPOvU6M6d7vo
# DATA DOTbFr/8lDs8snDo0bzui2V/97LA88YwSeA9F3RQZOESv5+EHubNUo+zuHC3v7sRmkb9MwWQ9zjsZIVGggsUHwLZq6gUWqziueHj
# DATA UUe5ksH6z3PNBvTvznRUY9hPCLZSe6+WlU1gtfsRLubreGWVWYDieCR2YLiiJrdIakNv62bUWfn3+ijr71niwl0A5ur4l+VoKAvY
# DATA r0qMiwIX2AuAWCb61ax0ebzmJrTU8a2W05XS0r3+s7wASs1RMY3ipHv77Xu18vq/CceKKBLNazhbxP53BQeMkrV9g04ZN9zlQR8I
# DATA /aA/HOERdHwi5BfqZ9ac6zG7iItD+Tm0qWvdnld+RgzXfDy/j4ccSi+dS07VfRcQDe/VbU3ZfAdhXh+ssblQvufXmSB7dBqzMfiw
# DATA 1bDh+R/ZmV0mnfEC35HCy0zQ2je8+Iu58pR09Fv35HmTow/YDwLtWc4TDof3gLpa0V81GSgcVROUik1XcHpgCdkj2eYSp9VtLB5l
# DATA meyf0dcgGoyrsDFe7BL50/FtjwF7eOK6Y7qUvnthDGLmKpoQpFT1ivtGegPubuyd6XftmlbRL/pD0sqyVgsVs6jWsjY7eK3uNqHt
# DATA 7np2VPsYG8eHPoIZogf4zUWGeGA7voi10P8kCPox2kYsyBPRxllzH0UMQ1SAlbt27oMhGFuZ80HEZlbaBq6GN95PNj4LB4rlFgoM
# DATA oYiBfav6tFpslo/6w8TpcGhkixnYIvZ6rK6y81jiSkZN2fMFnBaB4eTgxjsejM4BeyymgbRv1V3GRM86EjAmAppgMGxkAy8/X9N5
# DATA ulxFktSFUhWBj9MGkh8vsiSMVvFcg3PIg4j14Zalv69qXYShpkHAy+N8gpiK7EtSgoUdZzsfPtn7PPQZcW71UraViEFVQnVERxeb
# DATA IamNGE4jCUY5Fv20eH40mQZv6TGGSSuZxXX9pldbamd8uAVZW9YW0dAFEFTO1WKRXCdqXsTv7Q+DxaoGLL/KIl0/oUpH9QURxmuD
# DATA /BiiIPvPTqYuoy3OiwZQYkVrTp2MTIrBzl6kWTwVPAFQ9Q9ZC0wwB40HD7e2OB3FrMg7CHcggHCOZ0MG7DBbiqsgGEi1QbrT22pb
# DATA WaxE1UnzVWVueqeBRnfyDHsE2jju21EHkR3NL3D+6IzFgzmvZ+p9220FIFUg8r7lVBLqR2Hu8X4If3S0rle/pTWB1/hXJ6JE1S3W
# DATA nApQMGaVPrygRJV1pxq3FL7RxW5TwvvSTOOMJN4T41OrRotqDX1YAEJ7DbD+3ud7BlUfaZr5tfN4e2d/78njx5cVa0gHgw9P7Qjd
# DATA XUHzp/ioeWJNKJglgRwkQcFSTNXhgJlytNf6vd2JmrmY8p5aWLyJaYbjvhkboF5Z39/c2SZdy55IIL3wIYuckbmHq/T0zD1B0dGs
# DATA 7+882nzQ0cZkxW87T7bXv7++uQXu5NIn6Fs5boseueDY0bKTYgb/DI6e3DBQTPzulBiOzFH0qpTHjJ2C+ZyFlbql5V7jT9Z82FMb
# DATA 0lp1HMNVnXuMDCZTKYNGWxYKlbFjthSy2OvtJzJv8cxJo4B3GtmedEO7RTf8depoc7n3iSEZhKWCOHdCvHQNn8aFhQiFAF2IQg2S
# DATA qcFWpnu5kqTUWpHC30YoheucQ290ey1RCfpS0nMQ+/3KCzYs6NLWe4TfLxjC/eH6g+89eYyAplUh6ZRkKBDW4yqAEYArgqVOkTvw
# DATA PEPnK/FtYImOqgYm3TN9zS65Izi3A4vT47mNVN38w9QEIqWzzUVi8hVY56ejXElazgbqTo5OwC7QLNM/cAHVV4n0U6GReAM6BdtB
# DATA o0KoM7Tbt61LYBSjQKXAl3rbUawh3HFlOCXVEBnutZYPseN0dSAv6qE6Qk8ITlk7SAlci2oHuPR89QAXzLLFNQR0YlMpydidZU+B
# DATA c0mmMAZ/G8rCJYcjWjqLZPIwG9ajBRA1IE83krvuWUg+UWyxSh6emHlSF5MvV6kaNiH4g6fCs7ENMc0FhVdOwK0mdw674CL1ZDr6
# DATA Ilci5GjQqyfD/IyhQevMoiRyh16HGGlbsokISrpOgd2iaUfMEyzCIg338ucwp+Ib9+VCt1KaY9SHfb63v/FIyIB6ezhNqM1SE+hl
# DATA 4AKEUyTcGrxoeq4Go/1XV93InrKVFGqc+JY2ASvRki4NNlprQ0SbyZqmo81KelYPhC9JzJoRSqYpcRO3TPg57f1m8jpH6TLzfYc0
# DATA f9L7jJxlHB6anp2dUQgbbEJFtuI7FQqoF1eLY2aG6M0v7gv1Nx8hlpc4uw2IDXK3QzqJQY+nTclT+Zn6Gw6cM4VQZu8NzKBXq14U
# DATA PtspHW54gH9cyhgss5uQN2s3Xg/58FZye94Mmi+ktV376zkrJ2EIybkzCuxEMtFxf9gvTsromaMH5RuE8JjND2Hz+9IX7hyZ9OhZ
# DATA UMRxDsQSMcogUmYtQlGCpqPaR5eiIt+m3c+jyZykBvRKdwTVJKqGSEgx52ikcnU9Nb7+cbEOtCAZ35l4gzNU0bhR7XEVdZr1LBL5
# DATA TDcil9HI6EVe5Lrdf0EeyaKIpp2Zt5Womh+qEzJEX7nSPStVklw8NP/pF9e2AHIF9ZLj+PpiN5Ezl44x1WKCVRf0yUjilpy8OZl8
# DATA AbMddtYTUhGHM7RiUdEsLruLwbY1rrzcBTHJPbxEx6TpBQX6OLKfL+HDKrTriflBixAR+aOzBYu3gECPxUovEbTIC98iuLhpNRp3
# DATA 5QHeWSop0VNTPW5d51VuHPu769t76w/2bbSSxg2PGcTtpQal0tLbk3t14IpI9bkI33A35tJVhNHIp4LtWBHRcpa5XC9/MVaiLEZI
# DATA in0QpBl3Fp1R0uniCedGV/Ka69JZRD0y7yJyNJugDqv1WjIU24mea+4EbTp8r86/7fJn2jAJ2ZygvPEnwZQH8ekMrqG6++Y+ac+7
# DATA TV0zwM1i5x3f4My0dAfmqv1pXl1Rl7JhCqKzVCWIVOmS5O5wxIArqAi4rp6ZeyPZGAVrKXESeuBJ/xkGg7lHy/10yTWKh+OiWrLq
# DATA TX/F2749Y89yR47TywuzTsmqeCKidhBzI+KRyttQvI/X6KcVG91W6ol/AHxROn5M4L7hjZI/8HZ1+djttoxcr7GrttGIjIvybUQY
# DATA FT31UfdKxdHAVE/tmzrdjXuFTgoKVA/PQwUtqkePDI4Z511utzkTL5aoQsNzlaFEBiBJIHZwMa7CtpkHO9/f2P0cQso/2tp8sJ9m
# DATA VXTLDHf+8QqHFa5kuDhk6ywhWea0mz5hniL+eC61rBzwt8kbucANw3DcnMblXGwh9NkIb5qfbk9HgVlZovKIsjbClmb1Z1Yq/Ehj
# DATA Hc6v35LuAV/XpIXQXwq+9F3wHYSVRpp9xvau1e8k6bN8mE9wS6oP9Tnx9D7GU7FpBDbjuzhHGLnUt2R1SZ72uwOKttan1XHD4Yfl
# DATA cWjGJSMe9XWVOGejc7hKqLPu4BuK9XLUNDrG4urhXWT+MAyCIQPA5SoWuHXcn2CQyRDyGHEJ319C2/mxaHkmYG9R/C8tuqIE2IBr
# DATA Y9h0tfd14CDjhW5Rc4uGbsXCR14TBjsEMH6fbIJOZMkNcrfVuUuyBQcaaPOcBQfpScxvEBjF+i1DFiuqioWELdYjx9Bc1jFn7KjU
# DATA 078CZZzpbT0E2stedwSxcOFF4gCqfAwBlC2fPI/58rpwflpn4DNV17a4VDIZrKTMwgpFiC4zA3gzK8BuYzoHOjaSUcGAwPHzIrCP
# DATA GEfEGvLm2IHPcPiZ4VySZXBWU8bnEDcoH6ujlU4U0RydYnwIxpxrcABxUZMmyEpUD4geB4UjV2VoE2Sli7jC605YtZh5RF4A1DVz
# DATA 444GBBjUkYX1UQAHtLFnQOrsmjkOO47BzZ4Nq8qJuJjzZcyWXlR1bcO/A+21mpWY4toJQafptnEuXBv89iUDU6hKqpCEKXo+sZS8
# DATA yrfKPaMC2xDhLUKPhSjn3ESWhL3ab5VkkTL3fx0A9Txn9c8ixirTKf2df1kRkxyl3guQDELYCCiGuXtFw7kkuTC9cwNmXJogConn
# DATA bUkmRBF+1r70Yz3khrr2BlpsE11J7RjhA7FrRmQUcRVqudi8eOdJWxfZvyRl0RTBW1AOXzgNlIW+HbRdl7b6Yl+ZSL8K4aHuf27e
# DATA OOF/pR2o3Cqxez48YxQnZzKuM9UVoFGE3D3qH5Ebcb+nPuwf9/MJmnLET0aT0t2vzd8kFrsTJFN4IqprtUI+nllFZpEPtF6/tiC/
# DATA 9+gN8X9OxdigIdZ4pARvZlhmS7BM/Eq/cW7uukdRaK0rw2tJ8EkHY0u3IzC2bGz/FzlIED6uT2D/j3DYSi8AX4b13YRYSRSmBHE/
# DATA uyoq5bQ7UXceDACHfq8kAV4GszIqaCD1Szsg4Y3wE9MT3/PVQnDdvesOgCE8LG7dBY/+lkQBYsBCRXgpJfezvDF5Nhgd1tJbaZZd
# DATA 1gH5rzXonh72ulis6WeAq+tcLjSEmK7Wx1AZ5qwYC915KtylnAjXptnGNta1qWXbeGA0xzw2NaygRwbLgD4dddz8jXFZ1jo7bEnf
# DATA DIeUOm4/ZoZKfH8WUd5FfX8cQ4XR49yI+IgsGnwuteFXdXTsOBZM8SjIAinlK6aLvVTIkVHugyQw5ZtQVByLeN6ViWdlm8+RviJj
# DATA snKXnikpdmksRcytHV7WqGDdqBY7trXS+1kUmj38utwPIVJ84ZvVxxvbG7vrwqD8jV6urnv/sHZ+0SMqlXmRFVxUxI3IRjXE9IIe
# DATA FLoyDNO5UnxFuujVB3yPSm+amXOprCoX95CqgvQxngSdxxvbD110XWvvKJGSr6LaCU0bkQ2L41vQa4JrWmicdn9HSCEbrEkQKrfJ
# DATA x1wVaV48zxFnvKawNhkC39bPwJ+WWtQDey1rONOjXsdbl6gvP1+cqfH5fjo2Ykk24S+S+1qulh6zf33weuy0N1fetPFai7Iw3jTW
# DATA Eln3+mC8951DX83X6PvXVBu4KgNvGp2rhzdpJY7LWKfD5eyQpVIBoacD1oYaQiXCPnfzjyp5cYKuUs/w78b65NkMJvsxvqkJWOlW
# DATA ukkMPDmcDXuKjSeK/HUHCRBZzS4KJIyj2TTBeQPNF2RggD4XDZMIGWoGRPNOlxurpcvLEpkNNJetx0aRUPYFSZuVZQQSi5qErpoZ
# DATA o2at/I5mb3lCbp+L9YclIGAvRzRhJExM1capbg3m6Bqf8bZZuIOaPC+LTaT5MEKw8Xf4D3xZ4IbJounF4XUDOh6cfzrAoVIAnS3w
# DATA M+544LaDL53sm9YhQL2JsRe/jBZD9W9Wklda5njYFE9r51WN5Y9nqjNFInYnEsXoVNbN3jdbAXrh7dNgnhyR052AujNb9dJJ4DdR
# DATA ZWpo558/z3bOFpsvf3L4+66dwl4yG6q7GcwkbBmoelYoqloyJ47NJDon2niCP6zxQm6BqlkZT/rqSAhoZmp6EWzmLGAdq/MMXRHk
# DATA kKADFymWYKaCf8OlP+yPkovhntsCJIJiqq7zk6BDa4rkm+Nq0tuAMs6mdBEJAsxJbS/F7axOFZA2AC6uiE/U6aCqq9OB1eh02E8B
# DATA uqbk22kNeY6asD/4/f0PuBPuI62lbIzP33Qbq+p/9+7exX/V/5x/b6+t3bl75x39jJ6vrb3zztt/kKx+GxMwA5QK1fwf/I/5Pz9j
# DATA 3MVNUnPdbK7Vb6LIcrN5cHGz37vZvIkC4lTRGXXkbtZvYm4N9fjl37z6yas/f/nLV3/68hcvf/XqT1/99NVPXn6ZvPxl8vJ36q/f
# DATA vvoT9Uw9efk1/PXyq5e/VR8LwQmq+D/V639++Q+q8E9Kvqon6t8/Vy385tVfqSIvfw2vVKOqqKryV9Ca+r9fqae/fvUz1Y2fqn//
# DATA Wn1INariv331l+rlz1/+sqGaR1XYzebFTZ35RXXivRu9EQJOYKqO958+Hb4HfyQDJam1nj69mQ/Vf95/7yTv9t5/7zSfdjGvUpFP
# DATA 4SVq4fA9voHDD4+f9/MzAGBSf2pNHDw+6/emJ62ekk6P8mX8Udc2h+VCCY15a83WdTKdjpeBTzyHTx9QLct7kG2tPz1ffjwa9I/O
# DATA vQZYmFsuJkfJ07TIB8dP0/sJTbn/cHo+yL1n/dNnzhN0ymveT0aHP1TLz6+GivlB4cNukS+rvohHAP+yTOKafRrOjtgEXv/Xk+f9
# DATA YobS8zQ/HI2+SDDJjpKWn53A3eZEMaST0aBXIEudnigJu6vYa1KcggBOlxLIk52AXl09V+ztNMm7BRhCpiNgro1kbzrrneO3o0mv
# DATA PwSAJ8asVYIhiOanAD2Jvcat/v5j0JmDmHQMfirJj5N/P+vn0+T5aKBEyPdWqNB76Bk0yQcwjP4RjUx19xh+r3QLtV+KFXjeKJ4/
# DATA g3com0LZU1X9inr41ovTAbYqa8JVKk7yfBqrD5agcVT8f+y965Ijx3Uu+irlkGV2iwAGVbh3c0Z7eJO4TVLcHEoMh6gfBaDQKA2A
# DATA AquA7mmNJ4KSbOvskONoh0/EcRxHnO3YP85/Sha3aV2oCPsFul/BT3LWt1ZmVlbh0uie7p4ZTkokGyhUZeVlZa4vV2Z+X3bJx3hF
# DATA UT8mTQGy/pVbfow7MEGI0nuv3ZEb6QP3BHQTiBSyiXAwCY/bQwWnTp1lQklynh7Gczs334AbxE0P6Ae0jrKD1+6E0tvwVuv5PiYo
# DATA heLki4hIptgqlMYsPCasE4fVSdiXankP+Isux0ehMj68YUN63zuOUvRjTsu6KyP7iaPM3PdgHqIDe+p6+XaYoLn3Q9jjSZI+5Lbh
# DATA W+9QflSlosACMYd4VNfPa0pQKq+KOVaV8ISMTP69j8YhNeEc2NocnSMTp8+E+WY1St6/99qcbos8PEvd49Qbh8f0ITlGlBh6hWPu
# DATA ABCg5J/RGgxXYalJzaNnafrNG+8I0VNvW6CLnSZLNB0e1gEv3XXprfN7rw3j4zzfMjRkZcvoLxeLUocpNsXrBFb1a/oRzZ/B7Ksq
# DATA upQKFiKT2ZB6dSG9XRrtDuUVdi61vaba1QWp9ODe91JvHlPGlnOqJBpaRkuqlCSZoLoDVPcb4WSw5IXP0SThWUQUyk5yj0d7b5iG
# DATA JxhxsIMQNUztZYzDGyaRNOUwWoAXkWYihIGX6FuUcawwM0UOUyYNEoL6MYLpUuuXsT9T3jswuHuvjWhKAEucF3sUWZddFYgey2wD
# DATA 6eaKV5Qe3XhPt30hK7l8Gp65zyP7X4TT+SFw/3E4OEWGvH//V+9S+ZdW07m+g0EJ/Un5cnL6+Wudt3fe/iJvL2Z5BSd/zT7+ai7+
# DATA Yg//Ajn4a/bvO7n3y3n3W3HuYpF28Y1Df356EA/4F/tOGumTLNIe9L52mxIWpDeyd9f+0y4ycE2YFzMZqaOWVHYyKw7PqCZSVTCI
# DATA U3a+HAgsVQRXD0Ma7YIzDstNojBl0YApOW2yrEmFHTAVIp5GQ6+/jCcLlADjYyZFppx+P8MjjLZ0/nQJ8Ibcow80HsjKgEDgQDKb
# DATA nNa8dxYaww2gTg6Pj4ojt8UR63x5XEOBcAgPw2FKziIapcqwAH09y5gxyXsQRQ+9T8lWsC1ML1KMo8mcY17IpBeORmglAJJwFC1O
# DATA TQn/KlmmuY9WRSOkk3npcmagZh/bqqK05r2lJI1QpSjHcg60ApyprRA2njGGoRsg1pAAJNHwkOGecHK6iAeMbqhsUbrAXoEjKkKI
# DATA fRx6Ex3SGoyjwUMOnfISEYdPC5n5z8/+n0yVFdFi3l+UDZI5pcN40mqzmvcG2t/j9X3m1qCCnaLkKi08gawe4xXRlFpqpBPlyC31
# DATA 9TCmsWgSVRgHQi8FQFnqdpbnnPrEghubnqE7TI14fARBGdb83pvJyUxgHipS9rANyGKwN66UNbFTuSUDCKesUi/HCDeIxNDHSSZN
# DATA i92LKUP8h1E0zzt1OBgA+08SdIbBgK8fIaEYXIygeOLKJO+BdLKa937C9y251ej2KOUmQ12aHoVE58jwONKDBJnPexht4oUUgZK2
# DATA uwvV2JKMm81c9VbdK6NHBBZRxBNKzFTFiCcvhYZ8h3JsNkBloBHBvr+hDDAeDrJQC6WxPsE6DJHFmvc6Bh/Zw4AmSeEXIxpblLnS
# DATA e3BSjH8Tk1Jo/8rTnN2czU4znB1h8q2B/atg/WuA+kXQRHj/W4/7ySOCLz+BUE6frbRKV57goceEeJLJpNqPaC4cJ+lBNqWkx0+Q
# DATA 7uNpmJI1HNQPsVJylCL0c3AcpnvV6jycR+n+4SCZ0CNyiXDZ/iHGrwO/M390x6+1W578grT2D7GfnYb8k+pJGs4P+mSBD6tUtuGT
# DATA 8LEkE8+og8SLQ6gIVJfYpEpYL6omoxEV6KAWBNH0SXgwRjqP+Z4hVEe4k1TJ+AcPZ9R3D4L5oydiJJV4Nl8uKrIPrIIn4GsecxbV
# DATA u/SdNfn7eBhn5IZP6Wd+9WgSPTokb3E0q/LWwYNBBHHrwx9T74xHp1XVv/Rlmp8SaIFfPWg2548O5wIODqgmaMz0/JqPv4fSAgf+
# DATA /JGX0ZRm6Fn1t1LRGDxmi2JNU3n1ZdWaaTiMl5n6Wb5UKAfSHtUTyVO7VT+kqVRG6cwTVuk+LFXjASYwqk5qpovp2smvPLayScPU
# DATA LJOdVyvmoJL6ISNU7BrPouFdLF7/6PFKQbn4dgJiYiqJA2oZeJXh42QeDmg2eFBrtXRp1ByQjGNEACGrEh6M4YHUo8WLbBSla2Ii
# DATA pYvaYMr3LqfULU6LVx9T14bFHDRKjcp3ke3Lz9qWqWmeSD5ovN77IU+R2I1Tr/zRvnURTZn8aH/FhnkmfeDX698sGF2bjG6DdeH1
# DATA +7v349x0Ybm1jmW42tgauhCl/Fesi5J/ld2Auuahyip/FiOurg4i1O2q2TilLwf1J4XkCKv/6LHOXP2JqRCrFvxundImY4t/Eh0w
# DATA ciI39YTnR6Z/H6Xx8PCIhqFag0tW6Cb1utxd4yKZZzYNBpxMB6mU+7+dapNSHUHfgdr/8dY20qXza0FLpyoVSPmKjsiLP7YT7tTr
# DATA 5pG6V2vSI0/GfmUcVMaNylwN4dVFMqfHx76MfvI6zK8AkyWhCvSh4e+m872g1sSrK+1a6/ik0qrhyz6N6PWmyqmqk/3DCSEhMgmE
# DATA XZEB+ZWGBNbwqFRr9UaLHj2cho9UGfz2YHyoMtVPqH9OqaANznSwW+Z8GU4rDcpawBWPrPndC7JGeQlaqM7iu/nNDXkzvcRTtU4p
# DATA NsoJFp/knvEEFayL1u4Mxk/i6VElOz4yVsOaa4dWf1UGEi4XyROZE1d4v4J4dNVVIEznB3Uy5AomTHt40qt6bYzpJiPipOyULrTV
# DATA suPicDn5/sVJFM3Ykv1aq2TKfr1lhhVTbess90mNoxdSlx2py6bUZbBal7rWgjoZxFo/RHOJYoF4XGD0gP9IxwuUa+W/TzgccmEt
# DATA lPvpprd7oXguFdW/Cwj8ozL0ODBI5bDULZ/UEA16DJoGvnEUP4qGhz+pcgyGyn2ITln10cqH0PagmkZFbxiizbCAcnLK4oIeIxU8
# DATA +aRGkCbRg2NV1AnbaLviqEf/MXvfMPYup7PswB+lHv27aXzjDsrpezVCDvQaLisPsRrW5E3abFFHkLtH8dEyjQyQzK8OQo6GWunU
# DATA ukGa90+Uqtbl16qpxMW20C0970sfrSnAX6qaVj03a757vU2rh3lAKmZh585kVyoN3yvDX8vOJb/Io8GweBdVHVru8Q5tmUZzmhXu
# DATA NSpk59Qoe/UKtSwNG3mOntQGYTp8bHkWy+u02dWXrTBbpiMcFr8AX2yHo/Jeb36A2X91MI4nw9Vi8i01hM8rtemSJqWPbYDAVygh
# DATA /G4bT0/q8ATb+2000Fvbp9bD5xYNsk36t0H/tgGtSu3E9lloAI7ZFbvLBqBuHAwSKY2GUuaD2WIsdbIXzPY9XZZNLRGsorYnNRM3
# DATA Lds6DQNULAwS5hZPoQGpQOP44Vrh9fEBKSJWaTm5Thd9m696tvPr1HGdyhMvdrFRqkw14ujhpdBLWD7nSQ2xBYP2gpu0S7yJF3NW
# DATA IaL2LTWBb5fogcHaHshpyabCx4XBSuCePc57yua22IAqGfuP5roZpdUXGjIcnYz5WCZGqwOalPEoqnN0QEVZnJoysiesyfb3Asau
# DATA tTRqVt0vkGFFxyLXIO2mXbr6Ie6q8gKOeksex5zEj3eAG6U5Co0cNG+KB9Fju0rK8zHdHXX3EL9bk0ah6eWRBaJM1us7uAl51gsx
# DATA 3aD54A5GUrANz3wL8A2YbrVD2D6lOF579d0AWjGX3txyzOqnjJz77OhxKW5AHSQ8KkdHBNpusU3TQIFMItOizXTbq5PKDV2zH5aw
# DATA re5JK761hAvKQ7gAApWkJ5NCPHLgW/Msv8kjpXSFvKLLwZthmI2jYgX/cBwPh9HsR4UO9GciRBjOFk+ouz02cbBHDN3tuRHmB/n7
# DATA mhd0fbsqu5s6dinsFs5OTxCGfoK1EWnlUTiNJ6cHbxDESsgvVz555d24r/fQv5fMkk9eqUzpD6db7PNUl0Pyw/Eks6op2N0eVSzl
# DATA cSkqVQ5alfC6fqdXmN1yF1aTqIu662HRO3KOAzXxyVNs2O5+HejcAQCWTb6b59LqfZYNtOBf1Q2FsAbPVHaLT9KInUerSzPRDeZQ
# DATA m8eTSTVNTi5G2QpTL6K5aXU9jDbznzCIm/7fVAP0AiE8Tq/cC57wT7rhaIichPOMUIn6YE+gbQtkx7wYVxZDmZZxXRwgNwU/upMx
# DATA LrZhrSc1ykH0mEdyGcAP/DtVn32jFSOyQINghmS5mC8XfLKhXFkyp+Ld/lUs26xBszjmFi6S9LF2u+uwrFi0HuiMQT/5L9NoGId7
# DATA FkRr07C2/3hj0MGONDTaGHtVVKHYWxQmWfVObCxyGgPTXakm22Z4frpx/lnqlA3MXO2qLM4nTdClxWM1z40uBcY0WN2cH/vl66eQ
# DATA DSw2FGeIO1bLCmDYPC0PRjrG2LJQin7wnj2Xss0zKMFnDWNX7aLZYLvgOqxolLsxPxyWkdALe/Ve3jiFCUUgYTo11Sy6h91Lv3Nx
# DATA eRBZM//hgZxMyZR7zkuaWTWNhstBNKxOE24W+Uq9Y92aGCf+rcq3DmTTB30IR+g34Sye5iGj3M8f8qJIvOYXnQ055aP7onTDil6M
# DATA Kgc8BB9zayr4YYV8ZaXOGhUYBai5YZ/mpw/NbKN805MnhRVDvWsLOwTpj/doOpnx2if25R3cuXNyclI7adSS9OhOUK/X76gNXthA
# DATA 9HryCDfWvbrXbtI/vOwLi/dkAyB954ueDGT595Sf8wN8HpEL4j1TjXpj2Oxh4+O915j2hHcLvee3Pb83bgTH3e8GzWO/Pqb/dr/r
# DATA t39SeHgUjBqjhjyMLBZXRTPykNHTF7JLE3mazHMJkona38Y35puxyHD7p/iF983lu+vU5idz1V50Psh39Jg9ANGQ18JPzQY8q0p6
# DATA da/ZbHmNXtMLWvVJox54frdRbdQ7nt9sFCtm2B72o/pqrXYaXqPb+IHfaU+CwK/2Wl7g0+P17jH9fRdJt+pBMaloNPK5jnm68JDL
# DATA /41mq1VvRfnFqmn6xspLkWrXP24G/rReDfwmXlnt9TgzKiOeL1ZxxTcEQd0Lmv6xHzQmvu97re4Pgl73J+81Gz2v4ZP5BN2JX+9U
# DATA m50fBO1usXjdQS8Kw5UkOy2qld7YD+rTartO/xzjY5MuN5rdse/T5VaL/jmmj6Wc99v9enO0LufNjZaqti+SoR7ghOJjFQk+UBZ+
# DATA yPP7A9VZDvXU9uAb7Va738AFE32iR/h/hwbQrF4JDr4R+VEr6hyqGNvBN1q9dqfTOhSEcfCN/mjQHeAJDjvTz8N2IxgeyvL+wSev
# DATA PIiOksj7/js0XfgoHBP2rNzn7WMZDYXVLEpjPKuHtJ1ux/BUw25Lgkz5kH4gaNILikHnrgABc7vxRmp+852I+nQcViTp0tLcYTkQ
# DATA BnBW6dSaxyeVjgTCOGG1U26X6f3W+BbNVIsplgPlNsxTDbP6gI6hF/1E4a55AVUK5OQb4H8GMXYSPb7E8kC+FiARwBIskqBV/XLg
# DATA xkOItrwRoxgVqG8Es4XSVlaKdhG4U5G9FRtj2HCTSOXJal//Mbr6J69g9x4NEvFgwTvJZ7wB0vtzEJd5d++ZLZC1T5dRevqA9wUk
# DATA 6V62b91rbr6fpuFpbZQm0731z92fTOhR61m1l+8vo1OQPOpn0MNr2A5IueW5pfeq98krB3YGp9EUp7xF4Oy9cL7HiRpVciZOfhid
# DATA VrxROJnAuPe9xyAOoP9KAkLIz3vKHkgmoH39DlX1npWpV8F1tn9o9ItZx4VeupxMvG97e5KL2jjM8LJ9uqSuUFJy5cDKwIGHo5/C
# DATA acC0/ofeExx5HowpV+oNl0kRjz+xS82H86XYSpT2sX48k8f1D4eqLgrlzzaUvyL5hpXMjuLRqRbIMtWCLTZryjLCIfHVTIane5g8
# DATA 75umiECF++d7n7zyDYn8fvIKJQ3SomgCMdga7lanM+hGfDssJTlOTjamKWD00mnOltO9eLifl+b95bQfpXuc5iegF6Rfa7o2C48O
# DATA 1SbSPaGFQ+LCi0Fv+uQVfL1D3TmeHepjLnLG5ZU898sU2f/+h+/WZMfl9/h4CH0HC5z3Orj4foh0flTxHiPhJ2gMeTS0O5I8/dYk
# DATA Yt6NT14JuRrCGnb/gfsmneCbzi96E+UYlwaTePCQ+hS2nn4UT6Nkudjb20cfR6bS6JhARZ4pSgcK84RfVVVIVrC+oVsBswm83K6n
# DATA ZIYNzXujGQqOtsEDTKg3BWHIW8eU6XcVZwulkS3705gasuJFx9xs9+gx/lgD+wz9fVM2Zu2ppuaEaDpOU6EfQCckXpzu7VP6M9zw
# DATA RGX1z5G9H8qBi/A4+hFlskYPvhUOxntq8ye/aEKgOQuF1I5HF8oQviI/P/yReuOfyQgYZ/x3j2+gN+rnfvgj3UpU/9gdDwbQfUlf
# DATA rp8yZybfXyOvMlkOo0xlIx8Q6Vd6n9kkt7ivSfTRwtbWN2TtAXfavVPwgppnisaPd36bDPOBFIcGGPmM80ZPDnVW9/LH17QN2wve
# DATA p4tzHVWlP+9QHVQAuYtANU1t946RC6gU3/XW3n7g/bBW48/Dyro7TEMRAs5QTM4HD69WYSTThSrC6JY/Y6rV7ENfzod6M3lhA7+q
# DATA 99fVtvf1e9wP5RlJi7e0Z2o7O86EEqA4jmrcw5/Iv0XzNgteRRtPHuUGzrdkutnoJ1Mp5uHNTSgPUxuaVNCISGQFA3zyyrqdfHa2
# DATA +HfJGH+UDHAzSPK5PcjveiSWb+tMlE/e2DaqIEjOxmvhl23ZPlB5+QRUoFPCHmJtJgubLGdDfeoMKOvRXwnfzY5oMgjo4zGM98x7
# DATA 6WLJynRv2WBXh+ZAxXrLgtnkdqNsR9cP4Krx0PxNjeRyA3l9mlsxGONb9PfycC9d8x3hRDXVz5XMTMic8relFr2//mvKNQyCxq/p
# DATA Hv1J3k1OovQNqrw9U8XUETImcdOvLDxNKAkFZ7vGiQm6r37oWR0ClVo0OrpgmwaTN4IEiK7bg2YxN7klcln2vb/4C29PZ+3uXZ0T
# DATA ZIoTMiZg6u3uXVUU2C9ukWU9evOfcRaku/HHfSnLq69KQymwg5VDXf38JYc7+LYvd+TJSn1gdKznHkkxHkkb4gaTiPy2r+4puQ9J
# DATA i62Ucxhl7Dio5XWLrumM3I/QFy2jQHFMO27twIWH6EXIozJTqmSdyH7R4nCjQhx7+3fvMWb85JW3zaEwdJNX9wD7PnlFuh6V/1vy
# DATA neeA3N0XydvYVrcX7L+KAv/7b2qf0P9mb+pZcpIsONTqhQvPpxnLq5IAHzajBOih9e8h8HSneGv+Lp/f9R//aD2oM7TDc4OpdG6Z
# DATA AeYHMt3BbHcw+6KD2e5A9tf6QLZX2G6szkE/1we1TeSMfy6cAJxYx7cfzJl1D54tHkLWRJ/ezm/nbcV8Tu75Os/9opxqvIi4xQ6U
# DATA cv4l4nzvNRppy91QL5IhG2aloivrXdYKnlwIJ/yteFC9vHglXXqQoHLlTaezgc6GimPf+97K2hfDVMIDpYP/1jP8hcvBFTC/x017
# DATA QO0OPhhqL+ChdHGKTcXm+bnwBmTjkE/Eaovy1IYLmhbyceRln/yah6iuhzkIpfkp54N3KcVJWvO+N49mfM53xGf36SF1mJ+N1aO0
# DATA xrA6sklPtiGw4BPupjdDq4ESminegB2Zd7xSjFvzCPB5Ys42oQUC2Uc4l2ZoeP4Sx5xhcDjdzcoQ3gdLE+71ZrjM7Efyjph+Ws4B
# DATA G7KaByzFP2YMqZIRgjzUY4ZAaqrbEFxOmAJgtEwJRSxX2RC+nodtTQoOvTn0dhF6K1qY49dx/DqXhW0bAeJN8e48wBY2iw4Cr0Fs
# DATA E8R5hoHn2XG8bXOX2N3n2XR1BSTH6x+MP7Aoorbk6Gvc2BiEBMdyTEBXsooC7k33X5OYqO6AM16PQiNJauY5M1zlVzgqxts/ai3e
# DATA RKS5sKn4vCEKF6ch7zdqqc0k0Zx3H9VkZL/DeSxlVaIQxhzwbYeM6qdMPs0Fk81GrX2N2ZTICP2sozR84TUJtKpM6XtMpsxDryU8
# DATA 4OeZC/Dme/5BUH/tTqJQYfmelrqnteUev65uog/5XXckW3lRFFbXtalWwejBvBssbMojgg38BAOJdErv5T3BqpxqNRTeS5tmfklG
# DATA nviYXzQnP72QGrgjSWD+pGpL1mntVPJLeoeauXLPApwhJmTWAGBTUzFolG6/pFKB+MUAyvfIGdL4LKBRR62t/g8fG8245zNQNI42
# DATA TgVH1rz7w6HHZ2IVLMi0+8wxpPcu1lAUqycmAsbTLkG/LoFeBqUCxGnEwRuxC4PeNl9OJvzjEsuw5NTjVIP/72eRMO8IiY3w/sT9
# DATA mKpYqOo1iZS2eSzYZpwFgiUAFgylMRJhXhNnmBZSkWYy+GmWK8brExDoW6McfGA/Yr5MrjQe4KVJuDW+/qjZdoAOODvgfBFwLgEk
# DATA h5wdct4Oh58DxsqP6G3cOTLhzAuHqjfksLnE2QjnYnjemBHxYbSgBp0dCbVdkXpRtMWSEfxWoiggc6ZE4UMsg+RSfBbbFaUV1JbF
# DATA 18YN5p/TRM66s1OOGxIyMySVQDDYpwS+xVCyy2TYyWiE7V+g6eOxIPPGyQn97FELibvkuq55ClyA0pJydwy/i3EmGfHAwHVu0VdK
# DATA zIqLU3R6i5CjmfdTuKuJ8XSmRHbR3uWgXDggjAMizRMasfKSwfNWecogG6JZMjWcZLxdDEgHRTwiLJbpUW1IjTem0YxbiYspp3wo
# DATA hRmTiiOMSNDpSOZOAmJ0vCyZEmpcKHbBEKjgoaeZQraU883wlEfi7QVFG0qoEm2sy/hAxR9HUUTFGsYjpvaj2R2AGggOsYcR+xDI
# DATA rBayBYN1lOkXdEX8whDQ+4jlfDzWKUSCjKxYmxaBQTJFXRCD6PrLUzHq0wXsGZtEtxTywyhbU0CBFQUTXiVUNaZOKJXjlidghYeR
# DATA TdAF2euk0ToQiyataBwJpbhwGOPsnTg6wamKTJKs90PwvwypEgkXMvZD8YHzlgQm+ImHEnHVIWUWO4N1T+Wdgif1VFpTnY7idMqL
# DATA I+vmtlyoj6huZD4Ord85jpESTDJs69SDDHrOF78ziV/L/VQfbI4EBdT0PMwEC/Po5L2nyT1pdGWxB4bSSvLbxJCp8zxkeIypAQFf
# DATA aulwuYgxbIQp83RNFfMks5/KgAJ9KQkbE0LAdTWl2Fjav5wlJ2Kf6CXURTBGgrBVF/jNhNNfYF8lalv6IhVojlACD43s2wSXWHEF
# DATA dH5qZWxpiCdGpCvl6UJKzU3VRxiJKkxKSE2OA9LYkRGuMMgWhmGeIsxOy2yyZj5h08paOF8w89cQ7T95UjEaOosjiPymp7aCzv93
# DATA /vOz3559dfa/z75QGjlfnP2R/v/5+a+8s3+Bpg398Bn9+6tV6Zz/ST98STd9iftZ/OaP5788+8KjL782Ijq/o0TlMn+F0M7Pzn9Z
# DATA 8c7/hp6jZ3Ab1HO+ojf9nmV8/o5+EE2d3599ef4LnZk/0S2/FaEeiO04LZ0XYDaDQRnHl2jA6dOfRYE0+yhKKJ00HmgIVvPeejSf
# DATA iH+e8IgYydiQjeM5jRYTKxqhB0esIs6jPGaQz4WSyUT5J3qppvndKqqD5USVnuopTlqnOL/RI8htC+usa5mbk9fJTcfcCkiXXy4/
# DATA MBG+aXP3u/KdPfo1K+ywX1NuPVGbW+FMncDOjs12/RI7WHuPGH2icSp5iJHBL2oPAZksigrAdEz+hOuR6fazBWaqpd3KWpoTSZhD
# DATA KfFiRV/nYvPbHNBc07OelczOxcVwOjsOCdwEEtCCO1cEAC9JcPPWnP+N+P6dXP9lPf/tOH4xz9V6yDV4nr/edRNiPFYNsBRP8dVr
# DATA yrsq5EGvm87VSqJqPKqzFC9VwjeRVE2m6qbiKQpsLx2fLsZTTkUOmHAF7SrBo5osX4ikgXjC8jJLrNSCJX2B2l6o+KwckxuFxwm8
# DATA gtKa0TnGC0TchN0pPagRgzpXd5jjBVEsQuwHMOIknC3ssNggmTuNHaex4zR2blJjZ1evstM0Z1eUfMuQ/yqI/zoAv1PbcWo7Tm3H
# DATA qe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe04tR2ntuPUdpzajlPbcWo7Tm3Hqe08T2o7QSu8qtpO
# DATA Z9QaDV4gtZ3VteedNHe4dlXtYVemx+9qtwsMaa1mqdab7W5RNyeKuiMlbITDjZS9ASfaaDMNyIBTDSQZpsrwm+2iiE+DKnyNNFKn
# DATA 6TWDugd1G7/Vm/jduhe0S6o9bb/V6vZXlXKaDa/p937g95rjZvc4CFpTv+N79R/49ca42Tlu+MUsDIJhs99fU4hWt54Xwg96phCN
# DATA YgJBLxi2VhV7qGK9ZicYq1q01HPMAyvqOe0rqOewxVrqOWT8BfWcVrMbXkU9pzWMRn6untMO2n5naNRzBt3+aNjL1XPa7ZbfvXn1
# DATA HGXjVTZj4xcaoqCj3W3hpnWBqgb7kUrv+KTSZSRVWGNqDcaHOyvtlN+mAtx2aEsghroLRwuuR27HTnFVbkdNNLsGrKKND3knxzgc
# DATA JicHdQ/RjbqnW7Ig0MP9evUVOuxuoHlH1k8KtV66qbBWJu68JIZzuGE/wKq3UipJ6yK1sm67JWU11CjXpjtKbhlNk7+LQ6lqzNis
# DATA 4lNo7QswYqHy7MZUhdGTF6AQp7LjVHacyo5T2XEqO05lx6nsOJUdp7LjVHacyo5T2Xm5VHbikeA3rHvA4h/b38R27iqPqRyX/FZh
# DATA W9w/fGLJ9DyWekNl3OVkcOrIJPMqPQH5nU9eeXX1HcqoD7VDUS9ZvTG/RR3QoLsY5x4qkaD3cYxLej5D+ckpn87Rby1nqeb9lToD
# DATA bx1K44NnaGsyKJOFqr6Bfvj2No9/TVVhMLMpKi9O1RaPFnmZaXT85JV3rZN3phg0XKoSyES3dM7HHUF3R9B3PoJePBDmzqK7s+ir
# DATA pwY38m0+D2fUSzZe6C02OQ1H/piAFsac5Wwpivg2HkZhVpBu4RPRYLaEchF7moyGMzknrJlUeCtd6bTsrmfQuQjMzwhfzuR8ihKU
# DATA XoUQ6lz4+PpMu4j8rTkMqnZZrfLXK+wKE+RPig1eEYfrH3M+c3OFt9uC/jPidEz24syq6s0s7wYQMzW6fC5yvFt3mOHTfmqFoR2I
# DATA Eoc7MaDJfUzuuonQXQ2pnNZ31OfNd8vxema540+b7+QxV9HMDqLN98m4zeXnT1tI5eWgqaZzFxxqs7nDxWzhci9YAuLnNq1r/gui
# DATA 9TzU6XmAfNJ1Xq6zEtkmh/XNKCComi0vXXJt/Oc//g9TjnLGrfqfM0UpxpxJOM/5V9VSIu9JS5egSABGS5iKYQYmeOaiBltpTFbI
# DATA okzhfE42yfy6NDCj99EkdraQ4//gY12A/0jz0DJXNS9+aJLZEzJudVhcxbzsnpmffNZdIz9YbQJnuKyKYmpGH72kCxwLZkuhey0h
# DATA gDJr66WaKDfUyzbQ3/6vzQ2kjV6a5x00Axlyphvoo5OE+mhKA5unT/llCoLQmLScIRJJLmle894hLw+QM02OhZCCysCEAyA2OIp4
# DATA WEUDyf5h1U6RZrdQrfX0rWJKcGvtYoaFyzbL3//Pzc2ihhhpFaEDHSQpTUZMz5mpibBc5mlOnzldmVdZPnnzEB1rKNBBGHxHNIYn
# DATA J6qJijiSqdkZFhf8oHU5XgBEP30r2SW6tYbKx+VLj3C/2txSeoyXpvo4TKce7+7Kh7gTXBNxnOExuLCpZY6oYXj9AmNdJO5+NhQq
# DATA jYjZY8EzHc0ggiMtoGYD/YiVO+KFcHJgd6z9M6tOPH375MW4tdZ5Gg/0f//L7h7oDTjZKBWXYPGATxlXU77Shwppc5cKJ8xeHnrT
# DATA JfmfSZhin9wc9MmoaO8HAh6VgyGIBA0D6TZo8adviUJ2X4Su8g+7dpUHyWjh9WH2IVonH9bg4/tURVNw2YAzZkCeB5MDZoQOhz8O
# DATA sT9HWXyGxkoZj8fTeILzBqgpsFQQUv90GQtbDVgQmVhFGlAzQl9DVykU40oNVASBEtG0QaC5ItV97/1Exx41pxDPPlRMMElFlREO
# DATA OuFBXDesIv55Gu2gl4PcxYlzu1DaFUJpLnL2kkTOLqvX/VywOxb2X26X7ZY5NznSBbZqEqI84qDWRuXu55QF8gUiTbuIG9re93gT
# DATA Kt6rveTatbzX0ohuUvReLbm6zbBjS/AFk6Ca5xtKbA4mVSR2JGyQJ4kJXORBJqXapwLCU4hyG5q/vKEr3jIT+VLQAlIy2BkhRcjK
# DATA XNhrrEbxc7NN5nyaV+ICfx+RrtkRRANFYFx4ewwVuMUsqIVvFGfWgaETBazOSUVtJlGPYyaEWBfSWpj3AH172IgLvs3jgj3IZjap
# DATA LN6uCk7UWd7hhbtQ1xZquPYygUc7CQcfHXzcGT7atubWYd067FOixo0g9WbWYd8T3U+bKTpXPHw2ShW3oRLOe39gXnxssLDMqX7K
# DATA 5bXVrSvrhflCUr48tmlt0V7esFdrNt1fCrSXlhI2PVUI/xZi2pueKIcpy2HWTc+Vo2flqODGldNCK/AmK+QU5jSMh2wPstD07dc0
# DATA faVqFnUv9Mtlz6loiatzplrpvLwIjkPmWn/PRlSe1r2nQd3GVBIy06/eQUWcNxVMTwsd6MWVEMdC04KVUOcY6TOFVJOJ/ZZorv2J
# DATA zDgZgkd6JmVEJKn/mNWqJUMFSo2ewXNv6oEEY4vtnj1FEMITAAPZ1VMfA4nL2CPrjkMJLfO+csoJiLuxQKOeuJOsNlw+b1wfNM5t
# DATA Ld9bCB1PPUZRS5da+GIN8K8PSrbEAZkKKZkWtAH/hxLx++rsj/TvH86+hAzflx6+sSzfV9D6++PZFxDlW1UH/F9nf2LFv9+ou788
# DATA +53HQoG/Pvv9+f959tuzz89/Rs/+XiX6OyUh+Lvzn+Ma/fbV+WcefYEioQgBQpkQeZDnIFjIuoF/cmKALwLqL4zdo+iEsANPouch
# DATA qGuVCABG9ekI9BF9UHZpGRAa+LAqe1/J6iZ91jxQw3NfD1p6zF7O+TXoQpwegYyBxE+ixXK+VQLwPqguvOEyw2YX6s9OALCA9/Uo
# DATA cdv6f6vNcnPqf4ywWGElv7Vgb2U98zvRaTSPI0Ib+v631AUPLEOQ0E7Sa5YBZPYwloReLtj/qzNa1MWcEuCuTXj9UoA01mARnPr8
# DATA LB5h0GExeBZxxna5NHkEDp2Izy4LlAdghRXS4DZYYAvDkqn/5cdMbT7Re0+0oUlIlZA4a9xgGhcfzVZkAXc3y81YZ6XjPStxwN0L
# DATA 40QCHUK4PoSgpQGvBAxejiDgrYGCG8AEO0GCSyOC2wUEYqLl6jAw4LnpVTchCWiVWi1/bciiFhfj8MXDU+8oDYfLUIn+ZfnqA2gM
# DATA i2tsLDVYXJQ4lU2fWJo/5tAT1tqYFjGbRwN4fgPFdhIHNH6dmbmpwJnso6MKHEG+jA2wmoyqME4eZ8mGah5YbHF8NhTkgBgdK+Cp
# DATA PChtNRR/ntKljNdSVWsr+CaLhJxZvtFUX817P4KAnFyQTXsPloAhabI8GnvLGTXTQs6w84szJyPoZASdjOANygju7IZ2miRdFlDf
# DATA 6hzhKlOE65whOFVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVB
# DATA pyroVAWdquBzoyoYdaLhyL+iqqDfDaJm+AKpCpZXoHfSFCyK5/Walnhep27E8zrFeh0OouZwtEZ9rx3Y6nvNXH2v3dtYt3nDTP16
# DATA 1wv8juf7Ta/b8Xqtqt8KPL/pU3vR1aDjdbslWb5Ou9ftd9fJ8hWyzPswV/NLL7QkD/2OyW+rKDBZj9qDzprngyDIn2/Uc8nE7m7P
# DATA N+SVqr5aQV5fuz3fbFn5b1j1veP7W11L8rHZ6Fz2/X7bbm8/z39jx/zb9iJty483d3u83bGLb4s97lj98ogqfrt32fcXa6++w+sv
# DATA IxIpnUSLRMpYZolEDjrhsOMXRSLNI0YkMqg3+q1eQSQy6Dc77VYuEjmoD+vDkRGJbA7a3W4zF4kc+cN2d3TjIpEzjOfV7OFpvs4h
# DATA RyiPo2tYdwisUIfGXIwfzGs1IixAH3kZzWYwrV+zh0VVuJ1MDdxFRXxvpWLfqVHOboqVhYzqRQ+liygtqO9RVfJ411qrtS1VQ8+u
# DATA FnWbp3e1FOtGz1qxT74QaC0JOm7ZoaD2I0g5qhn9MI0OQHq5WaXR1EOlVNwt0K/cyJWt7cXBFNNkggdXzETgU7BLTXEKTgXSqUA6
# DATA FUinAulUIJ0KpFOBdCqQTgXSqUA6FUinAvmSqUCuijhOw6O7gHo0quOMGRX5jnzVJ1lQCUpy8T2bUQC96lV6mmzhbWyI3PP3X/3k
# DATA lf/4xxorHt5fyzPAz+xJ+uFcDhvgjZTMvkknQDr//rmk8wZ6PB9fmoaz5Shknn451SXnEak7z+XoGw5VhSK5ED2iG/nwJ8GBjFxb
# DATA QSGxcEbHnb53p+8vOH2/5giXO4vvzuI/zVn8jXycN3pGXxgREz6InB/3FrfybcPP+ezpY26Dq1O8HWhUTRZGfEBWoc696XRfqSTq
# DATA HjrjAEhO6KeTMMOauWAYLTutIpPkNJ7JulddsU7yKpDim8R+G/51s56iccq2qVw231YiJuv2NZP7oLUu84GV9W4h4/Vaa3PWjb+3
# DATA s64vKjvaG0ZHaURT9QtKYKVlSmBfMyVor63+hl37frCl8jcydOpeAouWAeJFZee0PC7rIdKdqfRmfcS9APswb1qs7zL0qhhH1vun
# DATA eSe3b2CSfaHPl+aOsoUMJfKkyDMak8jT4Jv7pyLlWBiXNO8A81fo1GgcIRCoACLme3OBDcMYcz9+DBzCTKlxEp6K45HmZN+faWKN
# DATA o2VIHmcRRUwNrogtPqUBjuAXjtYrUpA1OdqBwPPrd2C95BUdsnbI+gJkXQJNDlU7VF1A1Zu1lZ4n5qtiLwhNfRnyq+9Df8+wHWEV
# DATA O+c6Yj4ZhMQrhr9JpIujaZzNmYLG+8ioqzB4Z96cCJG5k4iVWSue3rMBrxTNsYyf0iOwnzKiLio4rpBdmfvI9b8dK+qjcZLGP0kM
# DATA 5Y1i8A+9LBxBXydKCRQxBZNplWye5AzpTFHEpFFqFhGF2Sl73nEyjUDKw7MJwn0V0ckQKh7cS96aHGsMCMGDVUa1hVUExQaOrQob
# DATA pgwFbDOMdN7fBTFPcQDE1gnF2gM9yHxANJhoOQsZ2JBd1bzX41kCG6JntMyuBgKz6NGCgSQvqaCC1DiaZAhbqRFWQSAxgSm/zBIK
# DATA XQcm1pbtL21hhElypEv4IU40S7uJWRXmbDEWZMH+EedkRUZ3QSi8JqeKLZ9H/OyhWFruN/SmSKF/zZj/dQSqdi6EZiRl0VOWC/P4
# DATA LBjktlG9i2xboT4QOi/pFdGposyCp55PeQiTMgormNDP9vP24ABgDk7DhSEMy/0R1QUZLJVRJpyKT4mqDLtcJ9hfwqaMIzSpbdCn
# DATA GWLjnJtHlMCCwGE8hBpszXsz4S4J92eYyUACpwDjCINfauVmRQGJkdWFvK8mL/1QNfbSYtA36ylGk9RcESdxKhc0yb6anBWf5x+L
# DATA Uy+9OFWYVtV5CqTGs3wsY8UCsdxc1F7R7D/V+3yjPDEJT5V0eBGqZDQSXu87A3ahLNczjKcy/lzvG7BN8d772negTPNoNogn1/sW
# DATA 3sP9lu5BegnNHkGv930tEbAYRWbPEHU8xpIz6m3Fd91ZTm5Mg/brN79ySrRuarU7ZbCbSH3tJ1KXlZ59viiEzZ7em9AwLVf2tSuY
# DATA rmE6vli/dFJQUBAOYA5DFnmFt8jrPl88yi8iheiOcgteYWO5BuE53arUi5ls1FYmx/m0t+IdgaE5n9NgFuaFmABjq5WZhw5oCmzz
# DATA xwprKyZN2aI0K82jCaVIgsbfQqBbsFpCL8fRxUTSsMlpONdCDju1wZoW/SCNOKJeYMPOoizTWoUvEXTLFa764cMoLchb/fPZF1Cd
# DATA Ov/s7I9Kg+q3LHP1+fn/wXJV/+ad/y1kps5+vSpu9U9Qq2JBKuhYfXb+997Zb85/efansy/Of0GJflnxzv6VbvkDff8ZvntnX5nU
# DATA oJq1WfDqZ9C1ov86TasXQcmWbBjPI9hABsYU2CHLPYuLILQVsycYIjQBunI1OGFOJiGNGQcteFwaKWGeoVxKMMbJ/lrRyKORI+NI
# DATA 11YJq9exgRb9JMJg4QSsbAAqg8Btq1eVW+TmtKtACT0svXetZBWbmLnxTTa4mxGrIq83V5t+YaXYJJwMw1PeR0j28TByglUXtdu1
# DATA 61S9jm7ALTCPUpwVZcZ6HMcbscC2nL70CLuDy0Stglhb8PR6P8jyj9JoGEeIRkOjgMbUKEW0K19OUeNiPCM4tJQa9qbLTMYzgWGn
# DATA ouo9iOfRiorVLpa6Gc+Uut6zUq/apRBOt8qhgCujAC1TdQXn/1JEnm7J8V+739/J7e/q9W/L6YsxFktvnPyz6iw3oT5VLKI3jiZz
# DATA oBMCHpBgNpnLC5yOTxfjKVZkpegH4mpB9I4TLgv+AGlpVIusjtKACTWjdwjgh8fkJzNdHalQm/HWA6zJpkvmUqT8T2OjC7Rde0rt
# DATA jkCEKcISdcRnusQRc+43OHMJcViAgOWJ2BdkAiGq6P/DArzgfYB6E4WSAuKXMIECpKboH+ypAM7Ta+TLRQJ6qAErdTmBKScw5QSm
# DATA bk5g6iI/stNcZneoe4uo/Sqg/Xowu1OSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5
# DATA JSmnJOWUpJySlFOSckpSTknKKUk9N0pS7UazHXSuqCQ1Go1aw8ELpCRVXHneSUfKrpSg7TU63U+rzarf7Xp+q1kN6gH99T2f/mn2
# DATA PPparKFB1O03Wqt6UL2OF0D1qeH59e606gf0T1N9LQlBUSXXB/11QlB+TxKm8sfkuLX0UcOSXmq02lbTKx0kESUqCldFzTBqRSsZ
# DATA bXZ8L+hSsVue3wimjW7Vb7bUt5V8Rv3+aG0+G6v2VW95zVZr3K777/nNwGt2/XFL88VZGlitZhCtS3LVYttNymnD/0GvOa17QatK
# DATA //jdaUCvoWbp4nM16NKX1R9KL+12241gsOWll5E6kh6ipY6ks1lSR/16xw+GRamjEf/Pljqir+GoXpA6GvnDUd/PpY46faqq0Egd
# DATA DcNBq9fKpY66zVbdb9241BHvMKky9LC1hFRmi7NPH57Qk/9SN7cnA7amkcwMton8sOfK37yD+lAhCNc2QThZelsVKLLSXg3Is4eV
# DATA bXP0UPRwV3EijTSCcgLeJfz1lse2O++NIkRWC9qxQE8g9ObylBq3g1btqKYt1s/m4jglIack5JSEnJKQUxJySkJOScgpCTklIack
# DATA 5JSEnJLQS68kNFI6Qnz0igpcObk7+pZcGp8OZfUQYj8EbiqZ+SkLGVHy1VNz9TSiEVld1upDbyNdVhAavUo1dMT6QB9TDuXiSVGI
# DATA SP3+gJLnn7O1P78zAykSwAK9j+87XXvfR8kinMj5Pr7rvXAxrnHcYG/06smr2aun6mZbZyg/yeKOSruj0sWj0ta5Jndg2h2Y3kzl
# DATA 9xwcpMaZ1FFu5uGpF+L3Ar35gplPxJ7RAoYiHHZTwc+gzZtMkpPtZ32n8SM+fjxPk2Skzx+DZ9x0VPK/2IqyTKPsKbjNySOmpyjK
# DATA gqoE5dPHLe972XKOQTUaqh4dZ0b5iJCNEjZKyeHBOkGnN4kXWMRJaPKQMRO2CJkM0uW0fwhumHjG57Ezc6h6hGDvMZ/f/Rgh3AKD
# DATA Scqc7sKgnQ2ShJ8YLOeg2ZZzzdsYtN8AhkhPZR+dxy4qL9oIJOtgAUSS3KqzKBpmejiT8maLVOAyteM4mQz5rCtyToWlOTDTgaNV
# DATA RvjtiLI8OWWicFNtpu2EWYdp0nEqXbOicxkwkZskCxSdLvWTk4kXTrKEDwZvpQh/m8ybu44c26a3RqnVeEzY3Ge0ydWlb44zfYr+
# DATA BLaI4ZnJfSY434txvOYxo3o+kg+wISUCPXo84ZO5OBuf1bw3mK2ZbdfTAjUwB8o8UkVpwyE2AnFa5hiiYvUPFxeRunPNcZ5PyJEY
# DATA XkFsR8X5dw9HafAy6jrhlF9Hjo5bR1HCD5YLaVxsq5mr08DCE2/Oe+PKJFYqXDCLn4CmnsVxMsNo/lDSk/gKp0jQcGJXSWzOc4fp
# DATA 9Gq85q8LETWqjjr/pYnN0Qmvm9n8Q1Q+Gm+E4LSMTjdAaJ5rWwrhEZqCgaiX8xHcAKe5YWZkUDNTfQ/DLHzeDVCc3+dh32AlxSZx
# DATA e0zgX5+D3HkibkbhZhTFGUXZpNy0wk0rdp4+bJx+3Ny04gGqIpfDkezoKcVzzw14GxKlEkijyxz58vaOLpLF1A+YActcyNU56lcR
# DATA JK1vlvXMQ3t0y3f1F2/vmxdl1n7QZLhwMVfx7K7Lc7NlZbm3q4IqxxtZoWSy2CGX6vZc4lV9L0CqlazZldkoKqRuyZoEPennQlRy
# DATA h0zqB00uzYUc19Y6F2U02JbRjUKoMn+Ft7J62ourhipdLc6KZEeGs/RtGluod3hHZi5e8drdb3rGbr0pQerMazTVPSeIT9MsnybS
# DATA 0VGKgZKf0pJZmH6LbhbfyMMRf1U8bDIzNSKnMbPVxgMz1OGN0SNZM9FTBiyDYVKPtEpUZkzPZY1lmsA2E60yeVpWITDpz6clkjt1
# DATA +iDSLGg7qJx+fbC3U99x2Ht7NN8B7a8l0L6sys4zJkLlHcD5BtlVAGqL0DDpYKgj2IYvVIqwWYXmmdKnvhC0gvzfa9Y0KhG9Xrei
# DATA 0QpV7lo9ox3Ia6191DmFLb5FIK5MwlHFKOgwylpmYwWwSnaKneLSsmq3+Gvjxr230xjrNtilyFFEugSN+vgRMAxH/+U8F6sdxkW4
# DATA QxNIzAKjdcsuilVTiEyFn1QdZOAtXAryFAEMTUutiKpBLSa7dr4fYM0KOSd8V8q50O6aRRXKHa9fmD4hHKN6WUZpkOI4GbZnW6tF
# DATA TJ/KS084i7glw+j2O+aWj7XNElb/5fw+wEqQWqDT0+eoSI4aFhf2eMlkYlb9KI9KfBIrEFgE25xRetm6en1puDst5SACbgPo8Fja
# DATA Qf9w9sXZ78++Ov/p2ZcQ/Tn77fkvWdQH6kE/ZQ2fz+g3qAv9alU8aOXhsz+e/xJyQz89+9P5Z2efn/2GfvwFaxD9ruLRpy/Oflel
# DATA J75E0h7f8xXdQ+8QaaGNYkKUOt7yOb2BbnSCQs8/ov4++Mt4nZhHE6UWdlqRBUFckoFW7U5NoyPoL2s6Z1n4V/ZqnHvKpM0FlWka
# DATA jbdqCL0xDoXVwKIMdzpCFrpWQ8JtKwmta5ebUxPiDQHjZG5u/FhdWK8pNIrzYfrteGEiwdesJiSixowXJFZkKfq87DpCu7TYtasJ
# DATA 3fdEeB1C4NXFsh+ZlpcIfow9tFNPdoLXvPcSsoCZEUKkRjwG3zsoPbBGwBwegGWh2uwS4vNENn2kCB9OWY9RgnUMvkSsESSxZfGg
# DATA 7Sa5GcSs6WfPSjpoexGcaJDz9Jfx9Fon6IoO/uUInd2Wc78R376Ta7+cZ795xy5muVoD+UbX2+stNyEUlJcMJFqUQLaa5wUibtis
# DATA qTf/6fwuTdn5kBPLiegGhAJMzL+zvgmWwFhtRW0J5bdMwxmVLjPlltKa5EVmaDqnIWy22Ek2CPhqgYP8qAdKaZTSaJc7/ViW+/XC
# DATA FpJhMjkWMTIKQGkkVWUkkU9FULliefoEMj/JSKSL8SIyRO/BAsWOOeIRjzzqVQ9FDeWEBgrsGUQf5A0GKepOB0SdepBTD3LqQTeo
# DATA HrSbT9lR1PxizHvL4P0q2P1pobvTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0g
# DATA px3ktIOcdpDTDnLaQU47yGkHPTfaQVF9VB8FV9QO8ruNQav+AmkHra4776QfdGSKzLsIi1ozw1Y0HNU3ac3ce20Qp8D/IuwTSEGU
# DATA sE+HSRqY3sD3lcJQ4fZ2vXnB7ZbOD6Xt0T0e/Vb1e/S3Tv/2Wt+l6xO/V6drbS/wm3StXe30qkEzGDd77wUQLOp0x53m1G+0qs3W
# DATA uL0uJ81gU8aVgNGdo4IBNQMfmaE3TKu+Vz8WiZ4t1RiN+r32eomk+op5Up5bQX3cbtbfQ6mbvdZxsz5t1pvVZp0+lSWIemGn316X
# DATA dHB5NSCxea0GJN3HUgOiYgw6jaIakN9pdJs9Ww0oqDe7rWFBDSjothrtMFcD6o+GzeHQqAG1Gp1+N8rVgEajwag7uGk1IAVK1gc+
# DATA dFlLWEt5Imxcq25HIR7dDLeT31sW/jETpXWTIh1Gw1y30qw1Wf8nYP2f1fWodjFTGtxYw7RgFy4I1XiYVo8wNYaeRX0YHVWstXf7
# DATA sxf05o8q32jUW512n8N++5XNKfUumZTOcjaPBpdVJdKYF9HDFUhlrchtXhxXS+ESE65m9MM0OhiG6cPN2kN5DVfsrG/GHCXYKzbE
# DATA 2MkpCTklIack5JSEnJKQUxJySkJOScgpCTklIack5JSEXlolIaX085F1rCs/z108x1WW4RHdIDnlTXWk1YWwIwDdCOo8g2mNxXze
# DATA SKZMgL5yyJuPt2EpSdiqQhxUSWbq+JompC0eFJM+KhM5fdLCnXF2Z5wLR23cUWd31PmKR503kg/ezBHot2PmuuCztByCLJ+e1Ueh
# DATA nze6jdvg41bOBaZD9qoow1HKvcH0Iopm86wZsPIrhqS5u5abu2WTNPt+vUjT3NpCdc3OD5QuavTiC68JljUsynJPTnCtH3ot4cHU
# DATA ppBu83LPhzT2KXkhtpPX7iSKJHDNE22uLvIt3h1vkUYPmSvywsda/CIbBkwBaJg+ufjsHSnNDkTVb2n7hMl6MNkXl6X6vSjMliCN
# DATA xsHaQZjmBNUPFkLJRyNJkizkBjnWDFqf8Ahkz4hHnZDPqnnfZ+c2iY7JaDAAYlCdqrS5GytxmiQ1xENpQnCy5n3ICwACjeQB5ltU
# DATA xH7kTk7R0NQQ8aJAXw0xrcKxfTlH6qVLnPHGkesQB+zB4Wj8OfgDCbGRzXLjZzQ7W2bzSPgPmTE7nC1HcMQp5lKSIHSRhvFohCvL
# DATA PvOpx/DTlBjL7qzDeoqEgIqw2Jng+utyztfRWzv4asFXh1dfCrx6WW7rZ0zZw+va+QLsdm7r++SNGDQygGQcm+VUFKyjkG3huL5t
# DATA sp8Xgu/iJmitV+362qmt13I6XZXeOl/013BMEIXCPhGURdnmclJrhj+nBGlEUJOXguh1Ne914Q2iWZKQ1UThDBDlY5AICd1LBufG
# DATA MqOi4MjmBhhFqCvWxM+E4RLCPATqHtIbtGLI5Qzne5qIxbA6mXD4y8V4UqgZB4YcGCqNqS6a56J5xbFzI4p6xoSGrAcM4eJkMhGe
# DATA /bJgt+onYZZT+NW8t0Wnm1HSOnq+ApffPE0G0RBq3EJFl6SfLiOJ5TyNPvf92Ig6GzXeBXlQrQk4jRciNS2e1GMuF87Bkjv5Ubg8
# DATA Iq/5IblhrRZY4QQElshyj5J3wIARjkYIinGoJA95Gj/9zgz+fiH6tUulFhFN+9EQJGjDqJ+SRxZVZHahTAKIHUpbpazF++f0jCIH
# DATA HJIpIA7KnIIKGmQaXYA5DvGaVIKlinyaMMBwEvXDtOa9C/yEbJKRUuWGSghsGGKAgSRCfyLEa2MmxltHZMgfM4u1UEKyGVSvP6WG
# DATA j0fgeZtGWPuLB1vFyMfMas3GM1sggsNRZFPkjyHKkYxG3hG5LF1E2SfpTZZUqYMQjI1sx5BXD0/CUwlM6XyqNsx0WIerj/0AJaNy
# DATA TvWSCQM34kvMwn2oaA1BhZnyyQJluMacC8IaC9gP6414fcpAtDHqrErNnkZ8C2jCWR88J6oG4ZTpWQRjEip8DGUSpn+KJ/RzRceh
# DATA uAC52M4gTNNTZm68T3UWctxOJSQK8yIep3V8jkOm5Msr6f0o5lJJnFixXyIkd5QkQyvcLm9NqKORNxxJXys24dXEvtGXT5n1kcaY
# DATA b19a7Bt5u26xb8HlsXRwxV8YzyAcHw1vQPT7dWjeK7pQtXXkBjS+Py6xkN7Im1jc+110DRljyK/JtpxMFHOu9218Cuhjo5KIFaJ5
# DATA GKfeQ0SLw9XS3aSi+NdjqmOJyyRhOjxCbN2Wl/l/lYzMVyzqAnWYL7yzL8/+5fyz81+u6sn8M93327Nfi+QL38XKL1CF+ersD/Tx
# DATA c9aS+bLiGX2ZL89+f/Y55Gq+xE9V/dSXHn39XCdFt9ELf3b+cyUuQ/k4/1uPNWZ+DW0aqNA4UZkXQKZxpjW7VmJx8yiBBLTy3Ash
# DATA mH5Dz9ck7nHE27bh5JRoGHP3Mr1wrtxlHB9lT7vC5Wy4VWXmPt+Sv9lpzBRmc2ZkuG2VmdV2uTmNGS6gues7IBKnup6MyvcNwf1s
# DATA BL2w33eRhqfXKS1DfSAjjJ0KgTnNNIDGeCaGhnDiMtub6tpVZcwgNIwJxvOJPYE6BF/xFEju40ce24X3IW8PkLDtEfZHrttULtqH
# DATA 4GjXTN9os1m0YE5z7P0gH56taMhss7zNOGWlDz0r/Zht2XfqMc6lP5VL13IyV/LkL0dM9va8+A048Z18+I4u/KY9uNhiudj5tsln
# DATA 2GNuQlKmXNBcWcZwTuQ5p9qMQiUxg/Ab0w0g0jWjJs1ktRbFMPoZ4lYhPXEcpywXg8bSsjJU8jDDRRwZN4rCWA0Vx3oJEZlToC2O
# DATA 7UqKR7LNDNME+tifSMTtKI34PIBUu97qpmLr5P1BhcDfL9QjOYT/5ypJLcxQlBmJUicW48RinFjMDYrFXOAzdpOEvxDZ3io8v5JO
# DATA 9VOBc6cP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M04dx+jBOH8bpwzh9GKcP4/RhnD6M
# DATA 04d5bvRh2p1mv1m/oj7MaDQKhqMXSB+mvOa8kzqMXS2Nuue3OuNGp3Ec9Jrfpe/FGul3Op3mcLU6W4Hnd+tUoZ3joNn+Ln0vPke2
# DATA 2e0rXRZuS2krabhT0WEJCrwSzV6xjZvNUkb6Ua9TTjAIGldNcFjvBZ32SoLd4Hpz2Gj615vDppjO9eXQbhRqy2uoQ6tRLpnghla2
# DATA GuVacmg3yrXk0G6Ua8mh3SgNSfz6esolE7y4p1xLDu1GuZYc2o1yLTksNEqreb095ZIJXtxTriWHhUa5jhwWGuU6ctgKrL7cK7ay
# DATA 3yilqC6kqvbLzr8dNUpSXO1eM2yuFUtbJzrWajUs0TFJPzWSYBZI0amu6KcFradLoNXtWQm0epdPoFCEXvspi7BbApfRMxOMpvXM
# DATA BO5ZemZhs91sREU9sxH/z9Yzo6+9aFTQM4u6w7A/zPXMOv12u9U2embD9sAPu7meWXfQDIMb1zNTUQ+1ocHMhCQYT1iSAxRW9EIv
# DATA Upv5WZdXKtcs+hdTLuuYfSciEBuHFclJaS/KmuTsQCQv8hRTV+u+F2fDTF/W75LTt9Pk+CjabamotcvitJVqedXZjploGymGnQOZ
# DATA yK+sHvoNa5FY3esHxSiMNlfeYzkOh8kJL8Rgxa3uaZuz6rbHAQueFZvZ3Ib9dHoSq2q7vlkDza7TCyIaVm2VbJIny4ETQnNCaE4I
# DATA zQmhOSE0J4TmhNCcEJoTQnNCaE4IzQmhvdxCaI+VdcfUcHeVlBk+U6ErXCR1EUf3UBFyu7Bu3qWBjWxmD6YV360fxq/xE4fxq6/u
# DATA P8ZFvu0wHu2dxDNCV4TDTueL5NsA8R9CFGP6A05n/7HuQfO7LLTGQiB7zaDX7LU7Qa99h7O0/y3+o7LQvwsM+H2avTcCGXj9/cNh
# DATA 8ljeUX7FXn//8AnTZu71f1j/0b279K79Q6F8w4VvctKv+odPIgLrigvOyovov3GCeyof+3S3Yh+dL8nrqWHviWQPxnFX/fzjJJ7t
# DATA 8WhFNQh9OHSGV9WPskC7txdW+tQc4av9CqHHHMmr0k7iuxvR7CRGw0xi2yDvSvegdqM3Sdlo5ojXMsaXGQEOkKPfz7GVYDbcm8T7
# DATA h1JHxd95VZom7moovufX94s3wAWr/LyBe2tyepqM7YmWrDNHPx2zimNWWWVWMYeBHbuKY1e5JLvKRlLsG2Bd+RB0XJoBZJIw3wdz
# DATA dhnilWdL5HUb6nQMBeiqRIK8ZMSFuUCWTj2Uj0jqe4FNdkWRzrcE6dq2HJ2/RYyO4QtMHx8w/0BTlMTo1D25GJ1+aEUjri1JPRKI
# DATA tFlLjn3SW4iuX3SnL2zAhEAvupEZdj86iSY0iF5wb1BX984IApfu3V26js0bvZxb9IVVrftLrdEg/igj9BANDdWeodchkGVocQS+
# DATA l6l2WEluN9oeJrHxsmSZQst3JHIq4N8W1AgOh1yfTqIWBBJnisaHinjqqUP3hiyG3rnCFjNu3LP5f6hMDWqYiW4URmR2bVobdVUL
# DATA THZSm/s6MIbkvsSBTgc6V0Fnji4c6nSoM7sQTz4zrr8HLDXEmeQQNyRHYf4GdBpBsmk8SBOLAm/JCFXx34XUu2YDqFusct8Zp5j3
# DATA KOUMtUgJU8kNkuk0Sgex9oGMXNMIKy3YuLAz9x+XbH7vgUSr+qeImUXYZQI3agSURPuXnCn2Uqzh31Ln3VYhqgrPwhL5kwKnCnPo
# DATA H3MAZK7wwWdIp0WcjsqfLDcI4aDO/FrsaWK+0AlSn4vI07rDDJT2UyvADkFT9AVoTcl98TYcqMH5mwzgNt01SKC4Qd3lmG9+I/+6
# DATA +Rk2Itz9AT5sQZfimDXCkxCqDUngJLbAu0ILY8+HdGh1tDOXdKBByWh3cMRaVndUXdp1UZID4t0wpp9LMJitKV3y7cF/fvZ/tU0p
# DATA ytlWNaugmKKqJANJF6cCxgjfsWeCJo9GkuyEaNpXBe4a8nzRuz8cghqPnhYtoAE6G1k/TxRZPxnaK3iQ4Z94R1ZE0YrJwKb0lpr3
# DATA ejjLVQFnQ5mUyk9vQxEGL2nUyckalSB97ORK9VqynitUb3Nz9RZsUWoZeFkwPBVkEU50Pd9nPRlyEvOK1JqeWHOthdgEsIinkS3K
# DATA Np8sefZM88ulIHpWQFIRfe9+PEVdjQitZWOIVTH0xiU/wNd5kjFEr3lvQXwRrxnG2WCZoYE4JVmUvI5aNv3tsvW7uW5Vz9W1ihGf
# DATA ht4FPug6fRN7e0Kv8R//2IBW0pDqBIsHM+iZn0A+iGxrSXVHbSFT/MzzqUF7CFrI+ssgojlIzfuAhmyaet8XwxbzhQIU6yTxeUUP
# DATA 4Y1D73X7DpwhlHAJz6TVJq+a9136GrEhU/tfmyFfuYq3jxCFav6YHC1NMiiJVNexgbMj6vhV4XPKtcDAHUj2BWOaSx3Kik8mY4Hc
# DATA DSNFnCZU0uOYEMqD74O7FCcDM+YtDU0i4UyLUlXkZfQbllAkb1zpR7FQnkKP7DhOqIeoh0MZeZ6PwaN9qcHjvy1jXvnUzls3glQw
# DATA 2S/5OBg2GyBjIA2MZDqEaveySTyn+uTOwWMLhM54etNnflMdEQSDKry6MLHy0OQdRQtpOq5CLCRmyTTChaNlxAMHno5nMlGhcWlx
# DATA LcPHzTu/N9gvQRMpNqZthkUJayxOEhmQpWoxGmcioSlEyVGcknc7QSrajpnGNjYMvzRdR9dPVc8nLMiszngnDU04rUij9bGa3FHa
# DATA eGKaYCGX5w4YKVh2QoYXYNZy5Rbhiiwb23DFXJHKukcdTC3waiJh8d8CFS34St1tzB1PGqV2kdbT1yHkks+2XMjFhVzWKCi4KMvX
# DATA P8qyMYDyXCkqFI4KrHrKia214E3iBY44MxMKS2JCxVJ5Ew7B5A/yeRKu2GctwfA8c5VfpJ9kHfyQVUk++nLvNRpIy/1NH30vHK/r
# DATA ylk+61y+XAgnMhyW5SRWjqRL/x0ksA552+lsoLOiWB7zuJtNZs/tsUaYw3qOv3B51ErMOLj3gDG5MRGIIIezU7Nq9d3kBHLIp8p2
# DATA vu3xhSWiU4Sqvu29QfdHNJgCDAGE5Ej425iExVM2uFl2IrOHBTbaebx0zPz7sVJ01dpUEKMNCZtBHxfcZQS8+smjaEUvqmgtb8cs
# DATA mMkBSKqO5WBBhZRmfxmWnGydy4T1uG2Vy39iWcr/DcnJ8195UKQ8+83Z784+X1W4LN35p1zwEvdXvPOf0rUv6b9fnf3OO//F+c/O
# DATA vsATuPdL3P57kcCk2786+835f4d4pUcfPqPb/iC3Oh3LFwCyeRnH/VN1ANGM9Sg0T855JKh5slvey5YyYZUN+axbKw9yB4bPYGfC
# DATA EYGZTKNGmLByh0OcDEsLY948v0XF8nWhAROpDCdhWYRw0ulvW8Cy1CQ3p14JHHBsDffK8FgFXX4qP6FM0DzxoTJJmOAMEbFrFbTk
# DATA 3RLjMON4DaR/VKBcIRgnarlrC167vOV94NIjwSpGO7rCw+YQATYtEGTGLAHab8ajUTzAhnxsW5YdN5HWANe3ziJKg35OJdy/omi5
# DATA kw1uhiXF3vWsdC13KoQTuHS+/il8vZa3vLyLf0kiNLfk3q/bu+/k3C/t22/NtYtZFqohl7l8Zv3mJkQuC2XElDwsFgzbSqUASHY6
# DATA X4grnKcYeqBTNw77MS/8LTLdavTE0REWWB6SGWQyjyc7VsvcmG6LZzYeeBKTQWL5SxT+MjD+pbtKXKIajSYgpg2U/wkN9TjDhjUQ
# DATA Je2oc8/bXldkJZUlVQtgQRaEOJdMkYJUUIeoAKx8ZtV5lFYZ1VELLKc8yh5aMAE3IstVAmwbYYPTwHQamE4D80Y0MHd2MDvNZC6B
# DATA h28P2l8F2V8TsHfimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3Ti
# DATA mE4c04ljOnHM50YcM2g3ItbcuqI4Zi/qvUDimIWV552UMS2pN7+Vqyw2iqpinVKFN+R3qfGiZFmz26531lQ4ZDfbwbjZnFabTc/v
# DATA jkXqzBIeK6uR5cJjjRXRt7qV15Kk2kpe6+1Nee33291WuJLXIKC8dtvXldeelddOd2telZjd2rw2+13+tZjXhl/3ArLf68lro3st
# DATA NtAZdNuhv5LXZv06baDZuRYbGHbCYXvVXpu967SBVvtabKDT7vY7/ZW8trpPbwNWcpRas90Ztxv1Y7/93W5JHpcG1EHraiJ2NJZq
# DATA ETsZli0Ru2abho3uDiJ2w1GrKGLXjJrDei5i1+q0W52WEbEbdAdRf5CL2DV6rW4nuHERO+yhqsrqhvauTUu/zlKr6zLmzO+/nC5d
# DATA OejayJda2xJ05ZT5nMpusdT2tliqnhPmia6uyqhYs55mYKKgply91oo6HGJqWHCS/zT4d6MLF8/IpryuKMOJMTSL6nTKatap7F1N
# DATA MU5WDNQi7tomMKG9crxgo9ic1QJbsOmqxTh9Oacv5/TlnL6c05dz+nJOX87pyzl9Oacv5/TlnL6c05cz+nLM3qik5DjmSYX+lnzl
# DATA w3v09Y7+VYTmGGx+8spb6vjf0JyExGE9VjJjTbZBFE/2OHVWVhP+zKz2Cf1vdn+B2yRZ9YMSYFPfWBxGpzukCbfHJ3jWJH6nnAon
# DATA Yz2asUcwcmeOB9EdtN980N4dsP8aH7C/LPvhc3PwPg9sbWdDZJI3Ps06Iw9FyAIEy2P6vo0L8dme03/BTqxexL6TBypvghuxxEJw
# DATA zcSIZR6HC1gR7yuBHiZDoFqlPpRxYoZa6IMlojG8g8E7WkIUrB+xNlhosX6D94Am6/DT3tt0NQHJvWY/FJoolmhQ7Apkt4kmcJYT
# DATA 5WzqirwB1c9nynEOvS8Ggadhc9GjuUwrFMt0mfVwK5NSqcshem2LXzDr9oOEPN1YnVaXza+afPv9EHSLhqY/jU7CFAfqFaHoSTiR
# DATA o/mhMlBvgoKwTgIH0OMwFWIKyXzxPPQiZJLU7y0XKJI5BF3mKF/No65lo9owk5ZgFRseILAJw8OXYRQaKvUwY5YGRawVsjwNn1aP
# DATA F1uy9w5Uby6ROYwiJmMWkYY2JBBgZtT4YaoEDJJJpvQYjZoOJ5M+9E4wCnF+cdp+SyY/kNesqcSX6MS6nYrDyA4jlzFyyaocLZWj
# DATA pboKOt6Ixm+Mruo7MfcBBgmhInrSDDZUYw8t7qpb5kS8DXFgCe6wCA7QYxqh5sBSuV0eWD9mRidzIVe4bdYvkghu1AXI7qASLFEn
# DATA SPaaABNf4pAQXn5BhvXzJsPmQp7h1voMSx5Vlv1yluub88yhMdt0YVp7/OI7Epnav7CaiyrM+nue52BtnltXzbIOmNEN762PuV2Q
# DATA 4zwBk2nrklXXa7Nt5VqZj850q5DnjYLIry/jydDyaBgtXlxd5PfEDYt3D+d89IYXsPVcyggn8+jFp0QUO5QUf0wPRdDjuu+NohMO
# DATA aXPgeGEiquDBWkMkf5QyUZ3x/7PoWGteGQqw76txXQ+FEFwLIYuO/bMMyGveXxFSGPK8h0ZGa5gl2D/EziBhXdMamRLKloGUOwuV
# DATA SN7M0ANTOppmiA5cvNg0Zfsag3DbuzoQ7kD4SqB6BW05HO5w+DZY/fzQxipnp7sBx8DQF2wWeMjtkK8yvfA4d3WKorSSs5iyqzEE
# DATA p+DrxN4qeB0kPhfKTrhXFUREnxuJIEq2jEVmRg6DbOJcvbJ6cv5S7tigwO/DKPQsgrzz0Okn76KfPOMYKp6QaOrmOyWcLFMIfNqi
# DATA nKzDilbwDyq2z7+Ccl4bl5SR/GizhKSuVxGRvF+I3COkTSYDUdo0QjOVBFPT6IhqzMRnOQ4rklj0nxHmzop9liwy4xvpttkipgmz
# DATA rEDwXLnmvRGm6SlIWZNZMTyehqzZyKh1kZ6qKDGTsmIPZCoZQ8w8mek4uZo82J00X/3RXSRfXTJ7IMXLbym+qV/NokgXeLMvd8wQ
# DATA GqdmJvJUWqG5KV+ymd/a3My6U6hmNkH/fElG9lrwiKEb+l0MsQA5oWiypoTY9SpHZknWCxeAMEXz0osknk2Sk8mpUEKnzGyMwRW+
# DATA yCz1UJvzBj4MkGMzKj5VE24v2q01YmGUuWQ7frhFzDgfr3SPFekRRZGcRtBiJZczGyoycG5JrQSW99NhHNIscMoAdRQtTsmfLlHH
# DATA sQpehbonK7kxM5nnRRfyrrk+WmaWcMj5PsKMlGNuHAHDAmEsgmtP3Te3FfTW2vXKY/CDncdgMtgF3SLqupE3Y+3t7OHpyvirtW2k
# DATA WYFqhGiaQcY4msbZnLmvvXd5xAw5SjAJ0yPQSoOZcZZpnfqTJJXxVfqKDK6jEBLJCAtcS79cX6rnf1j97s7DqvJdhK9Ar4+ihspR
# DATA DUOtYG26pKx7Y7hMNFgUHIpoC5+OAzkOmlLpW8dHM4R6ZCKqESYCK0wNDtCZzlPmq6dRV5qZ83EdfW+Hgr0QQ+ublxpaNa07gMkw
# DATA DU/QQXh3wiQeWQvVKrim71DoIQqxLZQqB7T3gndsPIMZDTeWhjyD5aLmccjPrGWr7QGDNJyjzvlIqN5PoSNkT9euW0t4pRa9XQHv
# DATA p4rQfv1jirkE5iAibx8PsqIE5hfnn519fvaHsy/Pf0Gffwo9S8hW/oH+/BQ6luef6YvrZDG/Ovs9/f+Ls9+d/x3LXZ7/DYti/kEk
# DATA MTnp39CVX7B+5u9YOdM7//n530JA8/znrI5JaZ/9/vzvKYmf099f0TspBdz0U/rht/Qz3fMv9JIvz/54/ksnk/lCBEqxLQ3DlRoW
# DATA leVx0tmBxKLYhfVpelDh70fY7I4o6gCSdUqo5TjkyFVopggm5hp6iMINxjXvrUfzCeALDaZoLORaAZqcHXirfuYbE/Jf0hORP6eg
# DATA acdQ9Zhx2wqaK41ycxqabJTmLmwt5DV1FQFcUdwk044Tc/sD/uqBtGs5AUnYdQpoxplkBdFD2dkY4cxvCP2g02jh1DN3absbUM7k
# DATA VVJeLY+nmOoiNWMAanhaRHxEbQA75mP93ntRmC3V8i3V2BKiUKyugJajsdLEnjPWGfIW8SRSIeuU4+UEkIbLyaqc5m4muRnplPva
# DATA s1LU3K0cTlLT4YKbwAVaa/MqcOClWE69NShw/UhgJyBwKRxwezBA7LJUC7bc5vPWp25Ch7NUfC40wtSsXWgyUxbf1AzFeeUcI4gx
# DATA UXqc9kEari1eejbMf7kAn34bKkNiOVq+MnsYLQaIe+8qx5l7fAsxUOay3P1PBScMsS8PrFFgqKH8epIin6wp4AFe+Ka8JcOqiuOj
# DATA n2cZ7yPzeA+XYBEdVCSvhOJKPEqpdfJGCQ5bhWYZzUlvOulNJ715I9KbO/manaZAlwHNtzkFuMoM4LomAE5600lvOulNJ73ppDed
# DATA 9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ73ppDed9KaT3nTSm05600lvOulNJ7353EhvNlrNYTu4qvRme9QZ
# DATA dV8g6c3S4vNO4puUekxu0RsIzViP63JwKuqGvbxig6bwUPEvQbuoX9gbjqLuai1DEzBojP2g9Wm167V8L/A9v97jP41Wtdv0CB9X
# DATA e41qq9rpVf2g7QW9aifw/A59aRQbo93ttnqRvKOY56AZ5Hmm9+V5bgd5lkVZ1DKMVqMdrUpZdnqe3+qMu91J1a9T9jqf9iiz7UY1
# DATA oB/a3arvd6udaqtV9Zu9krX40SDyS5qH/XY4CoN1mofNdUVpSu4HKscdS4SxaRWlaOPD7mDQX6PI6He9RtD9tNuuNqkkjZ5XpzJ1
# DATA PT+of1qltmg0qYS+V5JWDKNOs702b61uJ88bJWxVc8+yjHpRLdJvDprtKyg1ctfTSo3Siy2lRsrLoLeLUmPhCpQag6gbDS2lxrA9
# DATA 7AxzpcbOMBiGllKj3xp0Gzeu1Ii97dVtkIYcrhXjEmxsHtJIxhYlRClHfmlG3Ox+08O/BDU8hht5EtrfWkuM8ivDyR2j/oGVv7Vz
# DATA CU4RhMJ2zL+Ou3kOoqHpoQXAC6FQ1e6XE1aU8FcuClmqkxbVCf3bkH8Lq1XNlpGN7LS+uVbhUcAilVnmfPlyqbWAtV7CcaNU44XG
# DATA oPHkeiuQSgns5ts5nVLT8Cy2NBlyOpBOB9LpQDodSKcD6XQgnQ6k04F0OpBOB9LpQDodSKcDOQrRue/6VdFTlE3HEH8kNKMlHx/o
# DATA 8+4nkYpnstzjnpKLxAU8IUnBVN/GRr89nyUZB1PRfiwkouaqVipy5eJkhEQW5MnqOL0ctffmcTSI9GlEnJFD/LCP9ijqQOYnb9zp
# DATA cHc6fOfT4eUjWu6guDsovp13+7k5QP4gfiRdqEL+aXaKJf9YDlnawjfmyKNFmoouM5FDnXj24eqpZxwF5ZFXnZ0eIRU5mZmFk+iS
# DATA 9NmG1VJCj9zF6eZkitCofc7bMWfvwpzNO0rYFPFh830YL3HbD+jvFs5scooLkT/8QD6+CHzZpg4uSRL5+maSSFWbQhD5Ok5xjnCs
# DATA G04p54PEZhmPkDuZCs6D43Q+dFlpynMKAs9JPJITzMmCVSAydk0IQSEZbxSRHU0AiGjCksjBYy6JVkR5Gu7Mq1bJGztWyVuaE5R8
# DATA sq6Q18MJeAWYq5ezS52JL5gz17KEw7Si3gjRZXoaNcULJDyvg+YcuWb8oS5I6C+Wk/lIbHYdFaP7wSXr5Qeb60V6lLKU5ZCRSW4j
# DATA szClOak3ozmth3GGhUFB3YoFCdAM5OI/QDRsUtFMFMpASJCxjgh9nmO8Pz7V4OYZ2sh/3dFGPkiWzGHx4+VRXh+abXqu2aeT6Qib
# DATA RiDTQIPAHNMrdAhWM1IyRkOCGuTMBlRxk3GyxIm3mvcRJgTMrcBMCYLrjibhTwxRx1Oyz+ZD4SXr54Mt3LN6UJUaovm1N9eXpIY+
# DATA SJNj2ACVmWY3R5GRjuVNcmQ04XIAFo77M285Q3H1CAOCYBZEhSzTBMz7oIrmxeVn2G8+3LHfsFEr5hZLspYZGabJEuzjSzBVTAQ8
# DATA pHxGFvF+qGINh3pkAdNyLEMpwzKbiDcUc6Hxulwft0tl+7IwNOQw203C3SR850m4m3F/zWfcGyfTzzVlG+9jMTtaRJWVd7Xce406
# DATA dLmF9f5LFNdsq+vKVkprc6hcCCf8rUx/trIvUgxmkGDnkLzsdDbQOVEnje99b2VbpZ7kr7LLWY/xFy5Nwb9PCspeEJ9grRdmHBuS
# DATA edIEXscX8of46DS7m+eUt+5FonPakdjWM1uqxHwLwMFsoNoC1P7zH/9Bwwh+5TgQKjtBkN4imkx46qKEJoTR6zvAn5l3JCgrXLBa
# DATA xBAsbDRjGS+nfd1coZeOTxfjqUKzDFh5bnAUy8+C/JiMDNNmkJpZnF8e73kESZeiRq5QbaVRTjhn2AD1CrTIDOXSFSdhusKpW2xQ
# DATA FjUywJEVq15CWi0rGYfaHGrbGbWt2JtbO3FrJ1dAbBvB4U2S77JA00jx6DOZO+qaF+ILHLzPnhB+GxDAOT/PXmtZWToRrMjYcli4
# DATA VljTkKV+uvw2jb989puveHuD6UVC9/pRM5yZC2aFQQ6IlCXj/aLQvS0ZX6/5m9df1IYCO7NyaZfcmodNdvMrJr+968yu2nhBv7+n
# DATA +X8XyaJgEnvfvCjbJhGT7fzKBdVct/Ld2JptBV/NgpnsSuVVLjH5iLd4mK6QWRJRsLB7r8mZYJVntT3ZDqrll2T8iUWqak6+W4HY
# DATA O5LEU4o/CbZiKa18CLBZqb+fmf0l6HwG3L4nwVTD1MySwyfjeBLl40QMttoF9uqkTHlrVjqoN0c5eTPTA6sVTkBc2bgiW98I6pZM
# DATA QO+08oZKqs+MBpo7GEOqNfZQqZZTuh/bg/N0mE96EM7AHTynAsQ4pximc17o5cgxpMgRrjwZRwLg84ELJQPRNI9rvLBFoKPmKTE7
# DATA lNAQTWfLOQ09ij+4SC59h+v9ZUHPlggXz9F5DmHrcP0ja3B9cf4z0buCctZXZ/+ipLkgzgUtrs9XFbj+mW77EgJdIq119q9WOvSJ
# DATA BbZ+T/doka0/nv/y7N+MStfZ53Tjl/yu35z/d1bowkkH7+zXZ1+c/SsZTThxglsvBP5ncG9t3YBUYJpA3nWKcYLtzeAYVmrNQE9O
# DATA QxKz99HIOBPW7xPmDZelC027XVG6oUfo7OOwj3FKZuvChs02A7LzfoQZwjaxrY/pLpMhJ7VVgP75yHDbalulVrk5rS1R+zb6T7wl
# DATA 23qrdeePM2pufWPRwK5TYisUYSstrqAWCKUwTl7rgua6dmmtD0ICnfiZct2qV+r1OnsNqgAaomreB+RADOphBQuedI3DOdaC9c7/
# DATA Rdg/RCZFjjozIhRorugROQKcLShraF1obpthSrHzPCvxrAsL4HSznHu/bveuNbMu79VfjmDeLXr063boO/nznd35rXhzscZC0e0Y
# DATA 3fPUh25CI6tQcJb4yZRmu11MmnSHmVo0G2LRrA9kHmIncYUKGkPShzpNTEWYxNCSmg31a0dhPEG8chBCq4i1hYrFgrcNTUVPycHp
# DATA BeZ4ls1RJIRIqYfsqpaVp8ycAZm8j/LPKk28FX1MNofwCl3kM+V82pzjGzOs8PEcdskKUfNQArDJkCWzBBZk5qw4lejBKYG3R4iU
# DATA xcNQnWSPBBhGGfYhxtkY65ghohoD0V1BueIRNiAOxtE09HjnO6twzdkXOSktJ6XlpLRuUErrQh+001RnR/h8e7OAq0wCrmEO4KSz
# DATA nHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0llOOstJZznpLCed5aSznHSWk85y0lnPjXRW
# DATA 0GzWW1eWzmqOOqPOCySdVVh13kk4iyuW89LjihNpprpfoKNo+91ihTd6vc01Xm/0mqtCTr2AJalUUpa4VKfe7fX668SlGpLIIE6Z
# DATA gkq9rG1pSzU4n3xgrltUkxr2Gp32uudbrZ2e7/V77f6657vNXZ7vRv1O6JcrYRo0G14QtKtk2K0em3cwbfitqh/4Hl+ryrWq7zeq
# DATA frNT7XQ8v+vbSfOG0ZI8V3fYHfbW1SDLhZUsv9Pzmg2fDB6v9urjXr2UnKm7leR6V5DA4i6kJbCkN1oSWI12u98JriKBVY96UWhJ
# DATA YAWUUCeXwAqG9WEzl8AKum2/3bt5CSyaCVXp950m7UFAvrIYtyp4GvF4OkWPD8gZ3SeN4RT41AXWCaQ6tLIuEW85eVwKmVg+YOXu
# DATA sAT7DRTvKiieP6C9dnkeuG7Op6OEXY4Syuog4oRrFtvaxUIUFwJkjujZEx8F5PInjBtcs2JXluFaG/HRhlqMMGwS7TLBY5UdxI2t
# DATA 6Rd/v6Ceii9qozgcVyxsPdn8vPHTF7xmwxRus6yXMfCd5Li2Ge/maX3JmNfZ5HJy4eSSs+B0vpzOl9P5cjpfTufL6Xw5nS+n8+V0
# DATA vpzOl9P5cjpfL5nOF2xBnZCPhoe26tcCS6ZcESjdXbH1ZJkOIhgIW9VhPGKQqTrmvVYdgGcxhljBW2maII9vKuSF7kWQh8bo9EjG
# DATA ZPPauyUwbc0JGMJWMLmoiPoXtjVyO+yL5phJhL7TUPHJK4xrBJ57b+dH/wlHn2ZrxoL9wyeM0R/nucFWy1E8o+pQqmZMI6p4H46t
# DATA 5N/A4EPdFSHVCs4xTkM5Q8Wtjrf2sUeZ5pf8Iit/ilCXhhqchHo/MfjUO8GZRYU+6TfOIJk11z5O7VT1j/TLt7fhDm5Dap+8XHfz
# DATA ku0/LmRGyKhMHjRJo3oTTgMiH4L6D58YMP/JKybxGvJGbzUXXqWxCipsdI16e34M8o7cqGuDzx6Vy6uKa4xta3/hcq5rvN2Sockc
# DATA Xk8JMV6WOtsTDD1YpBOa8v31X8tXbAakr/t/8RfynR6lOv3klbdY4uGV/ccbkLcC3TQUZosHjNj3pFEdxb1jU7gSm4JjUfh6syhc
# DATA lt3+mbIrmACslEjI+iwm90UIc7v3vqbh5pLyQdYlqC3jzQV5U5/dz5kHJJd4aNuDD7jf8jYvLAptfKpQHQIWrL6XP3UHOdU8hHw0
# DATA diPBvVFiUlQI1Ku3k9s/d2QTL8Dhav7vNSsnFEkxrls3ocw1slY14bIsWR+nsYJu8Yy1Ggm7AcwYlizDA8LMZRkQ8AmIzKZL4XA4
# DATA 5Th1xRDoizEq42FDgZfMhNHe4vQAx0HIiD4ZLVhcKY04jM4KXEpwi4G+xwuDzDc+ix5xjFcxa1yoY/T1OCdvUnDgzoG7ncBdiSnH
# DATA cWY5zqxLoLqN0PGmuLTeEcImMmw1l1dBBDbzXNnnthkbb4PkXkUWdOXqor+md2JoxnF9G1jTJVKGyxwsKxCsU0VOJhzRZgEErBWz
# DATA d/sLhJgOMabJpwN1QSFq+VaRPxwWV7f90K8ElcaPyCnqHG2glFdBNXrXO/yJTbYoQWxuMWNr/tCKAnDAkg0nicdbSbYIDzcFeEP3
# DATA sHTnilDwRjJ5E8PKTefF5ZHHlEfopRRGWkdxtjQEZ3PpNRVFYfZfw+PwgQyxis0MCis6DIpuouqB+d5OZkUuNGHNCiHSYofkFD8W
# DATA OUyQnolE0uRUBUJNdwfDlRBw0dMnON3FrpM5p6zwX80zzQWPSBh5OVgslQrTJJ7iIm80AmEVSOJY7QLcXZnOSskQ8qmIDZPzqYW0
# DATA VjF0irmlXuE3oUM15zOWczHt/NcDoeZuxkFUB1F3gqg2FnEA1QHUrcDzWZO9vl/oJDM4ukU8zUWZHsgyKROgViwVQCmd95amQQTB
# DATA Io7vcHXR7+gqw4R9NXg5mS00PKJ8YcvZ7NTwQe7I4MrZNbkRJSiyAhA6CiCgzkr9PmJ+Swwea6J16sTxGqQqexRgYPxJqQMpJKN/
# DATA zMGVucLUE5CcjzgdlTvZc2OGpc1aRWbjA4v+yOcirrTuMEOi/dQKZMTOAXhHDIxyX7wNYaJH6ljy5rssHluRcTRft6QcZfERl/1N
# DATA /rQFuxa1wWUngQ1YlJr5JthYaGPsrpbOegUBdl0blxRgf/xkswK7VKwosGMSF2mNdBW0P9VK7B9hyyiVPF1mst2LLXDG3KmKSBdz
# DATA IChz6hXoGJswQmyg8PpLArqKMTUe1Lw3YyZYXTLRrjeNM549yl4XbFdiFVHeBCLXuLfyyrAoMUCCiF6XKn22p5a2L1nQJSv4P//u
# DATA 95truGCNUtFM6ZpGQvyLuGo8iBdG8p5/ydWXmPuWQLVwqSZzfep+QdaWMo8vDq8uYsHn90d8KJzmBtN+fLSE7qMK/Vb0cCdSUaL+
# DATA GBLYZwrfeMi/yYT9Omr0irY6zXaz1ffDqZgCqKzzqhNrwRQHDLayz1dYbcFTPYkWkMSS3U3maY9lPDB6sdDHKaRlRa1rBmZAdAhC
# DATA f5QdGj2pKdQGBdNBnr35/bdLGZ9onXHuqRSfLqNlpOvvXczgMGmjCXTOxHwSxhzM4QvquHkEAeg3pUPymoQYTpYbKieMqh/haAHX
# DATA J1XgDCEkTmghT0GmN4KKIrlKNNq1mJ4Z2i9Zke9ssT3lJKQOyyuU3iINj8lvnlAZdGV+qI4SjBVBdihmmRKGiYaZAgU0ys0WLByH
# DATA tIBLZH5CHXlmRgY1qk5p1Mh4LhmD4tFaVs3F5RaxonOPaP6rWbiB/Z5pvX60a71+xAp81nIVzjfmvVsth6XREfaDywERKkimXAa8
# DATA Tc5ebyjPM45V5MgwGo24hu1xIOxnTF5NMzQO78g9ypwxmgrqizHY/lh2s5YqtAgSZM+iDRLMFakewrV6d6Ge2HGwRe36o4FoME7A
# DATA nxUiXkotqRvipVh4s2X0qCUiW0Hvn86+Ov+bsy/O/u3sj+e/gu7d+U8hiUf//ers1+e/FGm835x9fv7Z2Zf4e/bHsy/Pf7WqqGen
# DATA w1p5P2U1Pjz71fkv8NTZ7+gi6+2J9B79/YNHt3xx/nf03J/OfwY5PeSgn0YnVSO997vzn9PfX+FnVtz7g5PWexGiNWJptt68TDkf
# DATA xuilM9kWDMWG75vYjDDfA44RYhiC6YeRgqxv4PeHejtJGg3iucJc2RLjEff2acJk/VuV9N6QfFkdyInp2VEa1M5t6+ittsnNSemJ
# DATA 6eQriR+KKQnlSflmjETWmmN0ciNq2byjeq4OXVBVyIQRb5tGs6XT09uhza5dUk9gPY/lPPQgyixxsz4BCD26CZ7nYeyjfFgic01O
# DATA lKiPVjhnnjWR/uVDB2i0eDrFGR2ICVFjGzHiS9nfFhngcqd6VhJ7FxfCaew5P/+Ufl5L6l3Jvb8kCzC34tpvwLPv5Ngv49dvx62L
# DATA SZZrwJLWe5Zd5yaU9MpF1YsiElINmW6y5BEz2yUi/ys+sSKiWLI4K2uswmRxHC2SOT8TZXygPSG4tBgnw2wXmbwPUYeyjFXOEVUv
# DATA IgS8cZeKP42xwSQhVIY9W+Loc3Ohd4bZMoUwWMgEo1TJHM+v6LB9GqH/cIlOuWWEB0eUABFYYaU6bQxZOBG5rwGC1VrPzKnhOTU8
# DATA p4Z3g2p4u3iPneYqu4LdW8XtV4Ht14HanSqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhO
# DATA Fc+p4jlVPKeK51TxnCqeU8VzqnhOFe+5UcVrtYN+o3NVVbzRqBcNXyBVvPLK807CeAXVt0bPUo1r1BtG9c3vdIq6caNBt6fqhjIY
# DATA k2c1STTyJJrNet42gajtyeGpoFdIr9MMBo3BSkMFLd8LgmAcdOrHfrP5abXt9fyq32h5vYD+1KtdfKn2gjUttyrN1wootVZ93Gx/
# DATA 2ul4Hb/aJDvwmxeozpnEVmTigs7aCuhayn2Uecs4G628AhqF936jOQjajfpKlhvtuue3/E+rVNYmWUu1409bTcr7p9Wgp69cuQB+
# DATA cAWhO+4VWuhOOpgldNdpNhrN5g5Cd8NRuyh0Fw57g2YudNdpt3rtlhG6G3YG9b4ldNfxG36zcwtCd+hS1e14w2P3Yt1a1of7TkSj
# DATA QBxWJOHSYt6KVFyDF8zy5bJi0gq3rASpdA2tBCJL8X47rXUR+Es5VY9jb3UGTuoZtQS2tugmrLqaSQPLixJyKm2Rrlu/VaCsaLcq
# DATA s7a2Zozj06tf9W1qcDtYwU1BESft5qTdnLSbk3Zz0m5O2s1JuzlpNyft5qTdnLSbk3Z7yaTdbDE3KTYf2LorQmpDnHJ7Zf9b8o2X
# DATA HFmWS0meJYtwIvejR736XrgY13gmuccX91+lGsBxVHqPCqLNwTGznPPte4V33JFv9GPGo8gieRvb8fZ8O5WP5TCZlUj5naVk+NmV
# DATA I2daQUymgOZIhztE7Q5RrztEXTrm445Tu+PUlz1OvYX49qaOWUsvYBwMvnZZZTXHrJ8hkcdtqC4M1fFsZRn46u0d7StKW93tZhzA
# DATA yAng1VP52KS+55oFRS2GacwEdC0l28Cxf1l0whYLXouq+ZuJb8WfgorZuDU0Aw5VS/1fkF39vMmvuWAy7LfXZbhrZTjYPb/sVKHS
# DATA xvngbNKVCzKpHsp5e9X3gg7ESg59K4ddO4PF7G3Ue3hD9ajIkAa9uHIPbzDKYzfGAl6YnOgDye+MwLKJMYSP4Wfs6ND3MoIl8wrH
# DATA NKmXThD1n5x6YNKEkcXQyxNQJNF6UecSq+Nz49QNVYpDSuL/Z+9tm9w4rnxPv9anqJkJB7tNAEQBKDyQaupStJ5mJJmXpK29a2kV
# DATA BaDQKBFAQSigm21ZEbJ1585MjGMdsTsRG3Hj7k5s7Ebsm32hsUfXsmxpXuwX6P4K80n2/M/JzMrCUwP9xCaZskkChaqsfM6TJzP/
# DATA PwoQZk5fB9hJYPSokPRxcOZPcE2O0inW3XlKxRJMQ7aILREAnAZnBUZeRu3iJJknazd3bDEAmGzo/dJkGOmO6F2avRxghtRnAAa3
# DATA 7w52B6sEIdpZX3M6oOHFOVjsILHOkl1vyTq79QW3W7eFwj5zeSBeMLcWgheNvkFOEpCpPymLbiv+QZuPkcIUWctQfeaqQs+JAsdl
# DATA YFMXFJAumpy6RE1qOTx1MyXEufqHrLZpCiwi/foEaVXDOqu2ZwrSvKdHT4RmqcCpND+VbbEI86zuUU7SJfSwUWI2VPYZKhh9SCNl
# DATA KCEwqUl5A0Whk9/kG4xRMi/BzXF+yGKvEuWIsljH+B0zUYt5DkhRFT2jaTwpsDI7x0arsucsNK14b+MD2CBFUGQF4AjGmmg/wMLc
# DATA +lg/AnRFxZq3KUVdHfE3tMRVl2a3iA0lgXOvwFO+gneEzbKi6oQeY5rsR1CxKnmWUZ2wsujQY1CBor6siq5+4WKMXyIBG7tPcpam
# DATA szSXWZq5ccp5TJ3H9DQD9dkLU0oMUqWsOEmSIavUcYPI5CkHA2kqS0USS6qeF8RZUZDBCLpzaEZYn2YqGHtWPFm9U+2KlxG3o4C9
# DATA yVaCUneUNqmWGzlM9Hxjxm7CBRwOsIFBBLIdFGwTKJhYXLZptepO4+dmuov+svp+rdLJuao+r75by3jmzY/rjxHL8m9Ljot/26+v
# DATA RrnowhCUy09GEXUmY3YtFnFkUVuGWN/wA2/fXsmo1Mp0QbkRP4gUgYymINgqNzgqkN2Ovb9tqhc9fJ1ivETI2EOSYs1DTnWk3EPA
# DATA 2DoM075oqWoLnS4NBulFcHCuJP8eHyacf10ap8b53KuW87lXa1q594gXapBs7mtVJkGxFEDnKctRijSm3CV+4UEEfBE263rqEK4I
# DATA lV5AbuXa4PYZFqzOMKtBS569RX0qxe7NCU9lxzKByfKtMlfrqo3AyrcpTCleJmPDKR7NphhyIFo6yE+seMRgWA/VPJpdKQqemYQd
# DATA YEfj4BrkXX2LvLuPKjARWYlsfTCXfXPVrlopz2VfgafSbKLuS1GkNE8VpVQQ+6Q1Yj96dxIeYiuvXhpgvdlsaeA8eWb34Vtm2Xur
# DATA 8ysbDRTCL3kSautaZ9KbzKkQbgTQfUIvPCCbw5jpZOE+oYY3UGinLqsOD5Muk/y8PtaBvYciFMxMK1wxyydmVSalgZ5ynTV50aIv
# DATA ItvswWzrmlZZnXHZwCgZZxwDeQNN5+EjXFVel5HnN6mGdXVehV61znuGqKJiWyC7EGi6pBwxYrsxRp7rWuLtz2LF92JurPLesNnI
# DATA W86vK8LrRXFIZBivXjyFxKzN8fq/j785+fXxd8dfg7H1jXf8r8e/O/7m+L8ff83ora8XgV3/O/30L8ffg7F18ve4xRMk1/G/Hf+J
# DATA fvr25Fcn/1hAOBQmhfUd/fZH7+Tv8FOR7viGfv81v+mb4+/ozV+ffMF4MCC7FAHs1/T1jxQg/eSYXc+DSyWD+qHLHNo8IOlD0hg+
# DATA UGqSGhc4mXWmrH4vHQplWDQV+OIBpn/xUFyQ0m7hQu3h9Dk4AFAo4afAYeSNqLzds6M08pNwsBbj9QZWxrvhkYmp43jZvhbVQVw1
# DATA yGtJqVweyUvVwmzJ6JGqloOY4jk5mr9faqO++Z1cJb1ImBdchiomooUvO/MjHS8H9Nqs6C6c6fUoykAHGQtiAkiq7rIMlYNLzkvR
# DATA 22AvkMgIM1TBnCKG5+cIX0ve23FXz46pd5PptTinVEoXyF6nV8bV9sxiK3tWaK/TU+HQXs4cuHhzQNO+zmYFvBSrLVdlAVyGAbDR
# DATA +L/l8H81o79UzIVcsKBf16xRXQYHbCH5gJpibShlzvv6lBW4BkL1ipMwn853pmprBG+BYJGQOJyYN+mgOOWy4ITiVK6Djchgj9nX
# DATA C38QNuCkcL1Fk3BQUJYcDWhxd4bii7pcjDDWJlRDeA25m2GeOMLaFDA7RmAeUKDi8oBzito4XDPxqEhZzCB2j6yLaTyKtKOKl88Q
# DATA OpahYbYUxGahF4sdYkBQjhLmKGGOEnZ5lLANh5yN5kCbms5XOw04yyzgIiYBjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khh
# DATA jhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYdeGFFZrV7v885lIYY1e0Gs/R6SwhaXnjVBhdr74gVf1m/2g
# DATA 3pqjTdWpd2xGy2hT1abkEJeRlEGNFSmFlOX7OaWe+bKr+Hbh1XP5b96ZCz1o+ZcYequeBV5r5QKXVGWB+9W6DQHLBd7qNdvt3nzg
# DATA 9aB14aHnQG81YbEJpMyvZ6C3oJkLIArCsFldaBb0uOf7zYNaMKg0Pb9xCoFsdZ1onAFAxo1NA8ik3eYAZEHYqm8AIMtdAYAs6HZ6
# DATA 5QxAVu8EUbNsAGSdXqfSjSwAWVDrtFqXDiDTDXQtfKrkB5pClrvfjI56gSDYhDaWD0LzxrJ+XOfUgiPTerSNRZklz2y6LFCqKwuk
# DATA YjseKqUla8I+G0S5N+c8CmIZ4Dmevxhvkh+QnQCTaolHsmI8kpIp88ssSxb6goUXVO7ouRb13n5ml8xFv8n23DIuWqvVytPQsMq8
# DATA mlKWK7fCXFmssXbyN875Hoz70GHIHIbMYcgchsxhyByGzGHIHIbMYcgchsxhyByG7CXDkKEuUCjdQVSIeJmou1cusNOdP43J7I7S
# DATA vZ9/VIBD9SDaYwu2gI72AX7aQ5W8Yyo0ny6DdTTZ2f0s7u3IQ7uf6aCphcIECUedqDQiC3W3qF51xw7+Dqs664MbOxK93TvoCj68
# DATA 8Tg7xtYVnNjn1hwH+wj1+6UUcexjzXuRfnqKkspKHjQxnuyo3gr6xJJ+SsCoe3NvrHbvpz+CYXeH0ofAX6Xfdj/jp/fGd/hMBsWJ
# DATA fvwLvkbxWJqaXIJN1t8xGX5Hah0m9NzosxpGef6m0nemvFdIOH3yxyg/e49xSCp//nJC0WeCB+VHnEj2iS1/5/PVr2PSWyeKBzs7
# DATA lNQi0rx7i01bQN5UllBMKMmmXlBD4tSX2I27+1lWYazLEnf7Pso4m4uX1SAVS+Sq5JAaC3Y/yzIMRYfijCkb41cVOY8l3ZDO+OZN
# DATA fXNpPCPT5DMV89tyJ07Z0X0FjghNrD/Aqbt//+Kf1JlGYPPim/4udTEUiYXgi/7umrBxPNIO+yGOS/Lyx2Lon2d14XNVR3gyqdvk
# DATA YlVWD9zJ1f47Us/2MIPVVc+6oVAJyvkWNZmNREpYCH1cHbiV0YXX1hm4WZtXT01whvS0p7h87e7CqvlZDsz1M+uaxEOorGbtQSUK
# DATA UdFJMnPAJdHiMyjxgOZDpk/VNdA8JmPFbi7SFOxhPKLp4rJAsZJGD0VzmeSYMU5n4ow6E05f4sXXl9iWJHMddCd4ZSXnr1+Pk3kP
# DATA h+BB5ID4qj44He7jVdNkmExoZraWKXMdRSuenyPcl0GaWdTYuGjUzDIRkzOyZrzcEpFUaV5hu+uXtTSwYDaNnBi9TN0CAU+pJ5nI
# DATA hy30/oSssoK4nkTLHpE3lres5iVjzCIB1xPWQ382mbLUV6zeO6aRfyT6CYmS+jAi9muEPk5THn2BjujnGo4zoZwJtaEJNde/OtEu
# DATA J9plDb8rja/rIOb1+iwGUysvW2WkvN4SXSi7KWHkGUcJGtphP8mNUIIQ0ANYybsHERsUHWvqhDIXVvCx6Ak1x3AQ96B4A9FtOB9E
# DATA QmoURV2NGduWn2IiqoAPSk4b0uqFJUpaDp6yCTxlmEjRsd69+rwOiDJhN5pI4Mvn1Xdjt49ws+/zp9V3anNH8YX48/OATrFzb0uV
# DATA /CYMx9U6+VlZ5FgW7NXT4vg8K8pGNoxfk2S2388awycMe2cJD41Lmo3IeGQtqmzDNNrzQRKztlWHzUNPn6CH1Thjsbkxy/fC2KQ4
# DATA 7EfTi6AMnCP/gu3y78dR+sRjZ7uFFoA2roI7mfSyZJy4wlPmGdqmw2E4eEJ5peUDOTzcNhsA082oRi8acRmweBtOQXjd2USL69Ig
# DATA dTFMi6wZbgtnqKzPt6xVS769TmO87Ptjps4sNrVP2VZU56JopZAhVo9GYFlIXrI0nSwmpIreFaXTkvc3DMSIOv1R/OksMgqKVElp
# DATA QgdWwrSPaUc/5JqIfJ2qinsBuZl1U9vm5Sl1UPd6kpMfUN1hFUQt1WwwpCaTKI1chdhCVahRg4QnC7fzBFKQc6asyr2QZRcV8m8Q
# DATA qUkmZ7vSkDOi3r38MPysWnB9uxb8ejhgO0JNFSKbRQPjgDMknY0xAaMEhpP2kZobdERnUXY6lzxeqUHushz5RLHdKNd6UQQRRUy1
# DATA yKKI0nHUiZkIK+qXkyPWMzST8FF0eBE5aI9921bA8voszIZSBVtB5ZqYi5qCS9OuIXdt6OwVqcdMwzohqDyUUYdkYMNUxw4Kr08W
# DATA IeoXsoxVQFn4kCo1dCAPsFVM7bG5tlCVF8i1kQXh/BrOr7GhXyNf05xbw7k1zrgmtNIFcmka5arK5uivMMWpmhvvxjNnZazzbjCT
# DATA cSXHnjd68zIHdn+rk4v6mpn08q4Ge+Q0V/Ssl3MpOx+JnSH0Len1xDQIu2IX5BwSvKuFfmYbyfQ6O2p7yq7yi+gWPuIN/XiFREo9
# DATA bXpG/d3M86tyfBPDwISMezJe+MwdLg7Dp3JHWc7JRWM+mrfad8KbZDglVpluHFX1tImq/m6iWjk1qn5z46jKth9Elj+dFjd9exY7
# DATA c8XEr7Yser4Vvcqa2KlVQePPknMBPP0Db+8W71MckoktN7L5MRnefVWkFbIsxLEQuw5ml3J1bkyD+1SO496SILKKbHwzVvswl1Y4
# DATA cMQkoslg1zK1cwr//4ls046eoNLEvIdR0oB0ZMpwGNLwDtjOmB4lAw0zMEUFymaxGkip6IRqsiWUVLP310JaYkhOBkWGWfKOLXpL
# DATA FzzMRGii8KIUvG78i1/EGFLYvTKapRDkT4/I9k2GaeZFtWPWjwbjUxaO50o1Wzy2/arZMrDkv+zZoscf4ENW4mcKTLZySaOMplb1
# DATA ERuWS+zlsMot1uFsQjYxmXQ27fC/Mbzwa9AG8wzCk9/g70Xa4X89/op5hH86/v74997Jfz758vi7429P/gs9+T19UtxCZhyCWCiB
# DATA c8geAxG/Akbx5Au64Xcn/0APfYvbvj/+VwpHP/n74++BS/yGMYgUpGMePg8zDFO9sokFV3gQT5Cj9ExB+Su5w9FIDBZOMnRniTBZ
# DATA RA+oFIVGAMPKEDyoJ9VGzziOOjQbXwc3fKi3MdAAwGg1hza0JhO6wK4abrhQKpeHNlR1RN8GzoYm7vAvC/dj+4rV4T5KempPy4Wj
# DATA DTkCObBhnHJld1jDzYrtwrGGbzwdD9DLhNoZMky6s0EI8noyZc2ekvcB+n7uu7J9Xrz4hY3x9KzZ/0RxmA25p0xlGxRcKMk01GtZ
# DATA 4UjQMQtAw9Or4GqrZb5lPSuc4elpcDhDN9KfY6TX3MKzDPAvh6fwygb3ix/bNxratxzZr2Zgl2o5lwcWs/BZtZzLgBPOpRIrACAB
# DATA Kc5f3LESq885zicoFJemgsqBtqY3UacoHt58LduKtUQ3rKQRe0Xn821DIqHxsmaxS6dJh1cceTzWqDjmx3Et6dJce5Sa6EezSeKF
# DATA Q8a/8ZAfkdkQd2IsjedsgpwFED3FwWIE3o3gjVI7qtVaIVkPVJzvRWGKCLFt15nCFSNGInt1hFIna+uqqNuzI6lfjlboaIWOVnhZ
# DATA tMINh5qNpjabWsZXaeOfxcS/CAvfsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r
# DATA 0LEKHavQsQodq9CxCh2r8NqwCgO/Vgs6Z2QVRt2eHzWeI1bh3MLz1qTCwPeqfvmg2Gp96jeK1YbXCOjvfjWofFpreRWvXvGqjYNW
# DATA K5dLHb9d7fTmMXYUVn0pxq62QDaUk34C8GvlAX5B1Z8j+NWaWVnLsbWM4Bc1o7CzCE60+IDNIBd8pdrKB9+qrgzdJDMXeq0crAk9
# DATA OFPodok0fa9WaxzUWkPqWou11kGttXFO+4swwobvBX6jXw+CuVA6Qafd7ixFUW6PHZR2o7GD0gQt7GC9GzQb3VOxg2Gv3avnsINd
# DATA +rtbsbCD3XrQCAx2sN3p1No1CztYCWrN6qVjB802NQj/7280X1/D7RP71luwi7Q5Pvc2M1CqqddbEXU3cViQ+C0FGAZqJa6yQOvD
# DATA wuLCC+bc7rbRqAskP+8mc8/zYQd4dfljh8nW6cY5FGjTCZkiRm4+qLvhvKFiYQPzkbU3F+gRXS17lZd5e2UxJZ+0Cnyf/Jf6Y8+4
# DATA 1xMH57K1MJ8na8yWtUlme8IBBx1w0AEHHXDQAQcdcNABBx1w0AEHHXDQAQcdcPAlAw7afDdJtngxhJTGR8UR/d0fNcs3K+UCzSzV
# DATA T4dchLsyZdOYrzfkkAwfdEMju8m/gkvXGSLgyPv//jevVca3bhSNSx/SfyPQ1ijcu3vl1z688QFrqfM5Ol6oQSD0owRR4ikPRVjC
# DATA ModvEBevfYR7mY4XtlOEuGuewid+1zv2UTZJnRelU/iRo9vev//6/0VkFtK+U62Ub8pVFvdE14AgNcrMIcTc2e7Tzna7M90v+pnu
# DATA bUlh1+Gs95yLbT0m7F00DfNEyXsP1d7WdlkKB3ump8Ofn6ORl0EBmz/MftEMsEVJgLMSwPL+Wn1W/12mdklFkNf0IqNr82O4HkOv
# DATA m9AP6SGf0X4AJySqFksB9cN4UvIexVN2P2nBd6mAIlw+G8vxZFW4ueP7YSZlNIZoY9Ljs8iZaM6cws1COT+JYCqHRm4HNtHVK908
# DATA o1OwVgtyxpAzhuaNoYUe1YneONGb08yo6yGG80DqKxMtuonBX3yStI0izkOj3UDNMN4fKfKX0lBT+MgJDQsdiFv0cLMoSaQh8Ktw
# DATA j2o8Dm/IZ/kO0aGBG3Jga7cs0UzZGPz1GKoz8I9lSjY2D4Z9F6La4XBfm+G+KCnQJ1FJn3KrWQ37YrejyELzx9X38vZc7lke86fn
# DATA Ad5l5cWW3JVHa/hJOleFuHIfrYJKV2wrAa48PkxErCmZQTAmhByLQFaGaClaIhE1PGQvlMgyiXlI49oBvMi/gDzLZJhXLxKVIrL9
# DATA kmy8CyEIQ7UjFI36HhvK+sypNBo1O1gu7LwoAG0W3sQmyRJockxLOWBswIIyZww9YAlCn49/deaSe7hxyT2UA+Zipeuiexe2CDrC
# DATA kNkAVBz7Sv07ZdJXNGZ1HMUSyqPDUHws6SNq31QEMkm9p/mM8BiqfVHcmw6iqQILTFRc0nEyPX+R5VJ2dWWW9SZbltlP1tHKVL8k
# DATA ZfYTCBAhH9sJRcgGRLE0kV5H0YJm+8LIotylThwXkx5ZI4an1YsORXNKD25TkYTHnbK4wyV9yPQ3Zq6YRsel356lR+cvrXyanoPi
# DATA en/j4no/BLidFzOor894VGlftPRNY6Bebx/+8CfRkVj77RAKWl4/GUrDwuRgxKGxRt3Io4KagBYGVA54VeyA78VPBR/H0ISsMOeF
# DATA 385faPmUXVmhZaPwlmX2eHWZ6fFc9YqiHIhrWXmJPwL78DEMUBNKhRU4EEcMyyN31DjB3jjvHpdvj/Fd1AlBhAzjnlieODbljWd8
# DATA eI7FE0ZAu1xAv5fF/fqXSGXTEnk/Usp1GD6m6idFuJTzQZEeYKQ5ibUhQn2Jx8e70AKORJBQwICq1XD/xjNrBACzm4eyONVGCkpX
# DATA 9O8uoM0sJuRMxXS1hLlzYUxeBj+bFYRztDlH27yjza5SzsfmfGxnXGxc6ZO7JMFpmZLLTA8jICo3bEzjYnuGUINLIs/lPFl67wns
# DATA fd5kjeWnJu+b4Zmw+v0U0FkWiumurEsZNe401Fl9Qw7bofaWGXAXzwvUrr2dzvBUwJ0EkAHu1HcLcLcUG+fLZQ2OK28MuZPdPHAX
# DATA 4oMwxoSCDJVizqs5B6J6IPMe6hAWfHaNMmO/sK3dO8RCJu8vapRXe/l8nx95HD1FT9S1nqJf1jxW48fepruP7Gdq5TVuwpWIOm2a
# DATA YjctWWrT5xdSZ7vuDvsUivcJWZ6j6KhkSz4rXWfpBOAQOkw8n1taOFGwOL1hbUzTJGW6Y9WZOguKE6ZXPHBT0MYdLw4N7lvEY6/c
# DATA /Vpdm1+stp15DLikAqtWylzvrBZOfdRMwy/VntxOvqZCb1rJsFMoWoW9QBb+U+n6RhTHgUwVWTV7PJsA9C4L20nK+qmWQPYGELkX
# DATA xHjOEHLUi0SdSdibWgi59/S14snfHn9/8quTXwMid/z7RXTcPy/Fv9GXr+mpL0++OPkVLnv0z9d08Xf891cAx9GVb4+/Ovk7g4T7
# DATA 5vhrpZAOha8xtFNpyHaYuGtv6rNlHnqmznh/HR6E3hvdWM5iiei92lfCs9/eJI5GXepA+NthMhl0jfUPz/dsLL5TuBLEdTY4Yrpu
# DATA Ape2UETZaZAtUKieB09FT6mhddci5F6HgAZrTXj8t/AkHEcumxGYTuGqOXLLi+byYHJ9ig6TCzI4NddXff00mNz9UCTBLwMox5uv
# DATA yHakf2lMENcVRnM0GAeU26zoLhwoJ3kWspkzQucm8yozndKGjZpMDaWDIstFVxRe4KPhDf0uW9v7s5AaxTSivu3HcfqkAOuHnr7/
# DATA 4KdeOo4UKQPH3yltShVmxjYQXIvTDWhzy+voahNnaRu8Lti55Ylx6DlnPVyS9aCxdGc2Gl4KF+LVGQyXZC9sZC5saS1cnbEglXRZ
# DATA ZhhD4Xo2tMug2FnZANAcFom70RgcKjJlzEBtcohn8yuypZMMhzN011jAewcziA47LFhSJKV86UT2iD+J2EEh3j9kWKo229NIT0XG
# DATA 13vxhE/RpunGhDuAtFLlm9UwMcqQA7IIJ+LnUL/2aK4c8wEH3hH0XvIJjWgeJ69DGZj0piXvoY63HFBQsLB5J/CC3SJnBTSCzGha
# DATA MMkM+QFdHEgH9ymT4454jzntI3HX8F7OaMQcHZyQR+sCiExVCcpVx7xzzDvHvLtE5t2Go9eZDnatM8uvfKZxER7Vs84zHADPAfAc
# DATA AM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8K4NAK/iV7vVytkB
# DATA eNXnCoC3bAV6IwqexYurZDg6OY2W5XtjTqE0aOayqxa0GkE0R1arVKgAamvIatarW2d+dbPSrtSrZ391pX7mV1ebjXate/ZXV6tn
# DATA fnW90qrWGmd/da38zMq61nhmZR3UnllZ1/1nVta5dt1qXmWG59r1dq8+b4bn2vV2rz5vhufa9XavPnfjKj+zss6166st61y7vtqy
# DATA zrXrqy1ru11XgvpVZrjdrrd89Xkz3G7XW776vBlut+stX33uxlV+ZmVtt+srLmu7XV9xWdvt+orL2m7XVb92paZC68yvPm+G2+16
# DATA y1efN8Ptdr3lq8/duMrPrKztdn3FZW236ysua7tdX0lZ266HStmrNir9oF4+aARv09e806HRrge1ztLHarUGP1atLz5Wg6OjsY05
# DATA piYgFlzer+eC9JvVamUxJkE58CpB0K+Uh9XAK/cr5bncaAdR0G4sRbI3z0RTr2Y0dfHnWDT1ZjmMgnqepu63qn4lyNHU5/jqoKm3
# DATA o1anl9HUg0q9XmsbmnrYavfCckZTr/lBp1K+dJo6O4OLbd6kbzydstiuseiZt7UpDmv7mXkgulmKW7bspjdqNHiDJrZnMhN9cbdj
# DATA HX5WeQ0fBNtsW0bd2paxEuhuhbqetS7FpZyWgVl20TWCjyX0w25yeLtFP+JP2VOl+HmJXjWEC2zFEmxlIbj1eZgF6Kmtpnr/mixb
# DATA mV/HS3YfqLVeXcPMMoDaC5p5ugtzJwryy9vl1bB1u6TWuMOX1TV2crNf3UHVHVTdQdUdVN1B1R1U3UHVHVTdQdUdVN1B1R1U/SWD
# DATA qmcWo9Ju2Nk19h2l2nso2h+Z8McdIVZxl8228uCIceUiKlIcJt1oT9AVdFG22aJRZ9dEZKIIG2SvEgT1gK9ilieyaemeZqPz1Fgh
# DATA ztVvaJQakI6IwQUxhTDbXlMCj4cKNpL9UpcXJNMuQubCxBdUc24bpZSG6minXKjXdmEc4aDKzq2ff6j+u733V3+BfycczEe39gtU
# DATA rhanncvWW4TTQ1Vg77ODcBQPBuHtSmE8mNG0P71dLUAy7nbw+c85KjyNNXH5SOPpH83296NUxkUWIPMe3nvvtsHGd6J4sIM33JzP
# DATA nh+V/CbT5N+KXxdo/ess/5Pp8M6FIgGIAA5N8hGE5sePY4HK+6WKDhKds2KJYFQQwQto6onQIb9Q1Rlo4k0hzzclc1nXIFESgmSL
# DATA AtJzJmQasnT1tXXmFGdw3FthyX5mJhqQSJuTp6Wns0q+ewcjCxxXcxo5EPtQCYCSiy15wzGWgeAvC3mBDqdT53TqttGpmxNzcYp1
# DATA TrFuiebPapbFdVGy88YTtFPW0MrHyUjZ3ctLuu3PII0LYaZV2m0KbDECbzbuxCpozO9YjVWLVTGNdl6SLo/WWpCjM/f1K3cfYGii
# DATA rkVHXLzhWm7qZzJuK8W0jHwFGzhhQj0wgEDdYBmnyCr6Uxaol+BSaPl6Mubrqe4diMVCa0qpzQGx5VlPMs4TylYU5wja+JSUGMa1
# DATA 5hDykb+kx9GJngKiJrJe6KnMwzRSrVLq43T/WNlFLLeXKd2qoVGn/5ExpDxtSEGxDngfUSqm+bBQT1QOxaxjUfJ+hpFz4ZFOfwbd
# DATA Yq0/psyVkseThtxAK3hgAaCKp7aQowpnFgUZl1Dok54bfSxjVmJEmEHF9CpzliBdlyP3VBcvOaJ6dW4sJjemyVixDbiuJBNWk4P6
# DATA WTobY4TGlmPoOVNd60Rdq/+fhk8ErgCrkO0ZTL7GR6pQ9eASHoZHmUUlA5DEHr5q73HEjkwdNwa7hpYpxiBie8jhuhVP1yWb34+3
# DATA fZJQprUxGIZc52jeoBP+LjwonmXba1VApkHl9QKFhsqiXRQlLGyNueRYSi7sUhceG7KNEpTTCRAZOg1/0hOMTFBOs24Y0BlmrcyY
# DATA aky106acygbqcwbJEXt95yFrogz24gucZaOOM1CdgbqNgerM0ZfHHF1pZl5zYWV7gX8RYTbI2anSYujvaZ8HJNgqykLNHmG9HoXC
# DATA uq7yy8+XmuhpQAdrK4fg5niLzN1XqYOeb6n6OFpuk1ezPLfJSx01Cwf8bVl7WTwmJq2/k8AtJW88GnV0dJT60t2fLJwyYw8+2Twr
# DATA hLytZ/kLp2sOAqY30mit7NeVzdjXytOcP9oYY4NtuXizssq0PDDzOmZjy5Y0DE4a7GGP6umCwXzlDcy8OWo5+ObwFfN14fVZjJq/
# DATA qLctlWKB2HUq4WOkXlygiEwiMl3CNlndCvAx195x+lWagiYA96t3Hw0F+E25aWjI3NxYyzdUROSD/KyFZcBBfR9HyXhALfQDXvdA
# DATA XmTzD1YzU8RFkUnO6YTnDcdpiIqrQW/GWpxHSnOUVenp6KrJnzH2MXvQ5amYaTLDwE4ImXEylgSzFNVVqdJeE7EHEzIiO9P1EbvP
# DATA 6w1eCov/SEdPXZSZNFvgXoiqxHmEnDycsGp2cjiiKRv9FA8hh64r69LY3JfJ3mJsXkKRYsdNdlb8Wa34+Srn/MzOz3xuA37ldOHy
# DATA /MyGJz7P4zBYtWuJ+boK/rJe+aUf3ng6ln07vApOpkyUzFLtaz2FZ5wFY/o965IB+DZPAzD7GwONjdH/AXeDiFgeYKxvyBjLZpow
# DATA zxVWq+z4TTnuVzOI1Tq8TPP44+p7UepstrHffg2jeDFlvJZuUodvjJhQhvnOW/HrpyKmrWDyeaAvmnjWTiuWYAvONK/6K+gfRVUu
# DATA YE8ItVfKhPWRNo9b2Gl9JeNNnxbd6qax5Y0cWQc2pI6B+o65OGJ3jo0an3bznHH5bmJ3z0vJYtLLNHZUN2BSv6FRydxBTCJes9Ce
# DATA 6ecXUG3WCqQDHoSzEc2HsCCQTvOMapP+LuA0bHbxGoFFGULPPgGZGQhp6WVK3j1cPojJ3rEXydgSip521GqGJ+sR6qhDT1EzscEj
# DATA FIDNUYoNazzr4BmbGFG8VqEMpUkYK3oTWNLhWHrqufLMHCiqd8w2keQy1nKPGCTPIhc5K3bJozkc0xIOE6+wzYOYmGnVTSLBR6mZ
# DATA nwdO1CEqGWUGI0M7U4X3MaPQ6ZzsF23WZAGzZ2ncgZcnTixk9vF/O/ny+A8n/wiq9fGfTn5z/N3xVye/9cDOph/+9fibk98u0rP/
# DATA 6fj74z/TfX9//N3Jb+nu4z/Qw/9G9/7q5DcFjz59T0/+/vj7k1+Doo2ghaT9K/r7m+NvmKP9BT3yL3QLSNp/9Ogu8Lp/Q8F+Q8F+
# DATA haePf0fR+iM/SUH8jv7+Dljuky8cXfv6TwipE0uGURFkOUFkae4U91UdaqYA4Q14GZhXyx+oESLUNm1BkGDsnCIzbjyIFC9M0a6o
# DATA 95toqD2zwTKjdS1F+yEeoj4ocujs3Hwv6x6uGp5tlcjlEbNVrUqtmR5f4IqZzt/djsKsu36dvnBlbEc01l8kKpvCZXZ1rEcytbVi
# DATA YVL3krKyNyi0Cydl3+8n0KkPATGnMXWk7VfKYHY7KaIk9yZUbgt7wMXnSxYLdVIH0eAO4trnbVJk36W2lypMpTfUm1O2qX+rLZis
# DATA NT0r9vWpkXfYazesn3NY13jr7Ubzl8Nze4Uj+UUO5BuN41sN41cyiktNNEnPdvs+06ZyGYBqk0bZHroqedx5K48Pl3NBdlJSGvZZ
# DATA KiOc9iUNPWyE7MuSraw+0/Q8FDLtpH807Q+zArP2QoY6NxSyGEPxJkTq9xPPRFfAu5q5zLEZJZ60muVw3pJ3j39kge5UyMSs6CxL
# DATA WKpXRUDpNBmTtdVXFNxp2EaGyQE7sR6yVBlANuVXJ05Fn0JnaQfOCMeXdnxpx5e+RL70RkPKRvOVDQ3fq7Hdz2K6X4Dl7kDSDiTt
# DATA QNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJO1A0g4k7UDSDiTtQNIOJH1tQNK1SjUMgjOC
# DATA pHvVXrkXPEcgabPivBE92s4PuFiDoF8vVw6q1fLb9P0X8/kYBa0leKum5zdr/aBWP2gCb9XMP9bxu42uP//Y0K8FXoUerZaLfsOr
# DATA VOmDV20WazWvSv+n3xrFplereoBn+cVqk69VcHvgVVte1cfduFz2Wl6tWaz49lt5J2SebVXtBmG9vIxttaRuBIhP48CvzAPa2vW2
# DATA 3+4sC6W2AOOzKWnVPDJYwrUAXvWs+lbzJPMoDBrthRhWKvXzx7DiV7MYBtULjmGrdQExbNazGDbqFxvDaqNy/hhWuUlcUinXqJGc
# DATA O4a1auXySjnwm+ePYVAOLq+Ug5Z/ATFsNC+4lLcB6ckgpEF6Mp5ZIL1WLfCrrTxIbx6bx1fCeZBer9uKggykVw+DqNE0IL1Oo92l
# DATA OboB6bXIOq42Lx2kx9s/i+us+1J1jk/3ufXQIosu5xLym/lZj84EtrHgsqW8x6bHnWKlG+3v5kKeI/S9FdG4HocFifu887vKrm9Z
# DATA 8mY43/z6vQqZJ2ubrqmVtPnO/tyqlXQE4+mNRznL3TgWcMRA+8KxMay45RJQbZkDmv1wVnjKC7aI51O1KV8aKAzLK9HA8sry7VAL
# DATA rygh1mSzWrN8MlF1Y7BLmKzioNNaDd3LSrhgl8maWcRibVPJtaqRcnavLxyeCqDWr5xGZQW13XzUQQAdBNBBAB0E0EEAHQTQQQAd
# DATA BNBBAB0E0EEAHQTwJYMAoi6oieIeW6eFEIc+C5DwnRRYhq18R/KDT4ftSW2Ju//THn4sorbc4UBEPGJPDW/qK8Xt5+VCpVAr1KmP
# DATA jHvzPaS6bXdXP27uvsOvMxVxZ1SIwX8b6W5vTz1h9Xq7d0ZrcwkAOT1iZfFT75FR8une3af6DdKT0RVl5z5V3Rn9B3qdPccY4+jY
# DATA zu5nuZy8w4eAta3IGbo7l6rR3l1KEB+/hDHK83Y0Pz4HhySU5OSnwvxR0NwrKQjeLptz+WnohzfUeT90FFmt3KNRlyVk5ZQx1Udh
# DATA 4D2UQ8dIwpg6WMbcmYRN2eIFcu8v1Nt3xfJfXjanpGSa7O8PcikpxNTOUYskSRzoz/H9I1MECqiY7HGt1LZ/2oHOI5K7W9jP/fQW
# DATA TSKoYic0ZEWUMaPOkRQav4beVn7Nb5ZvV6vlO/ulfboXxuLPcMM9Nup3cGqhoAKUbei4vKvvjp6OkxEE28LBw3A4fpzkny37i8/e
# DATA LJXriBAlZERFtLOPwPQXuRtKevGIVzZxJ3ugduRTMt5ZFmKDikkK8IFkJgsmAu64gw83fWY2Jj2vyUXKide//LB5h+vinjWRQUkX
# DATA qmWswAkAEm6UhOva52pOwsr4GsGoq8NnWd2/o6rG57oN8BR4iu1GXIT37u8dxiOaWJX4VDnXy6fTX/5SXTyM2k/iqf2T9Bb3d6d9
# DATA Gqe9NyYTrt1yJN0ap5E+ziKpB7/8JeaD9+5ThMLDMKbZH2cf+ukhxskllXnLVpSMrUYk/aM0lDuf82zfzhMpI4lz3rxYPL4uokei
# DATA wAPpQznF3Y68iKZpum1Sv2Omsku6Oj4fFw9oWpfr9FBk5jEZ8natWFKgqhSWBIk1fnrEBGU9x1n7mrR6CUZ8auZQrdOycVo2y7Rs
# DATA 8getnaiNE7XZVNRmpQD5ZYndvIF1Fx5doTYximzZFi188+wE1K5CZVxMAbr8GB+8HRRHemsYj2bT6DQda/2s6ZzMBSO5rFTD5yWh
# DATA ZW+I0oSurJOw1sd8Kdp8XBeK8Ufosji/ExbOoNLhBbS+rDRxcVIAcn8+Y8x6kpUT5kc2S3nJWvKGp0BlvjOfEdqDk2WFuTVLOj/o
# DATA z6lbr3+Xv/m7/Hw248HKVu+qbP6uSu5d/GB1q3dVN39XNfcufrC21btqm7+rtiC1fjfY6l3B5u8Kcu/iB+tbvau++bvquXfxg42t
# DATA 3tXY/F2NBf33u03zLq2vYtrwSnV1e/r6Aoip66FCkC5aicgabajveyJoJRydoamcdGAyQmL2AGwyT9KHkFqa5Lo8CcEveNWCF/Bw
# DATA 1ABFKxqxkKqHHQQctACFh4YEZkWMBqrl/lMP/SvDDCzZL+Ntz1SlaJjCvEErgmEQRJhiNW6vB7aBlPnzLybkoK1u6rR+6uRmSi/m
# DATA TGlbEOszlwXlzV3ZPq/LQHha8psXzO20xUuXwjpX4mRZQ5BPHpqWKlwUyIyvwcpeA3HU50QscEN5cy/bOaiNK/Fa6vmynNih3KHJ
# DATA NFQ0oZJkDK17SqE1nLDIFRyjZAzhaTKryL5i/imvvYhY61im8by1CzqMmKfzrqYCHlAFlSk38oSeCike0DsOsBNRqED7YJOx/CS9
# DATA nBk50OXTYujb5yLMPtaMnNOOvUrJ9GdjKeWqpTOWnLG0zFjKdVXOzfzSu5lXGlnPXlNd13yqziHLSh/BAzCi+3gzUqaxPp6gaUIG
# DATA eK6R7c9ofsyu5kmkNLAX5L2puRgFcEsZPFFTfK5Dc47lnNWwKKJu7qNxVTdjHpGodI2+MobNpNfzwoMk7vLq5yiJU3aJT7SmtnQH
# DATA GXg8S5hWdCt5j2iI9noUmoiop7xOKkeJMfgOJC4p719EIEdGC5x6llk7pUY/m4rhxjJyYH53NREOMS557ymdbW8YdybJuM8OGIWP
# DATA i8IOu+XxPOUAdKvRfS33xGfunpBtjZFSg9eZ8iiaihmRZtLPgwQbWaag+coGvHHIUEOr29MAvZJ3D5lJQcfjsQJvIwh2yd3xsLCN
# DATA q4zeDuUuu8w9nJFAXzxC7mj0u6SbU+Ud0tt4ZXxN8t4PYdcIt3g/MarzuMrmFpUEzGIpYI2dp1KXSj5NhslkkhwqfW+p/rxKrouG
# DATA q74nmTjCvs5k1oEGDGPQxXeVHeLN0iYMdwNNp6LCwKcoy+vS8ybL87NnDAs8C4CcAVl0PAWJYC2KBaoU4RMMUlMewvpkMtiGJbVJ
# DATA TBrY1EvFNKTbezihjqZgxkGpDsAhCiYAL3oSMXweNY+ycSiFxORpsiz3UZUHINFTZGYjDMxYU0rG6XwixZ46jRT0utRzXrlCfCRH
# DATA JRdm8x5hRJsHm9xGWqvXLWrHMYa5lV7ldU7k/EKJKYU1mZf5lfmV53ytL6+lX6RZmcZ3sa/h5RJpNBkLS5gF3Igu9m28YPKQS9ZU
# DATA 1ik6HasTRku52Lfy0gn2fa9umPkX3poNzumLf3FnPxnikt7WTZJJavMt//n4+5O/BZDy5B+ZO/krJlx+cfLb4/8OouTxN8dfLwIu
# DATA /5kJlsBTfuEdf4t/GGb57fE3J3/rMfryi5O/pz9fCuFSBUwvYqzldxT418d/1vRKBmPSbd+Ccvn1yT/Qb390CMvrP297JDOtSQIj
# DATA iU1hLBols/3+lBk5IjOthtdBPIW6hpwiNhOx2UjbLmRKYdQLGd4qAz5bMKnM3IBBgVkY8hnUtfzKR7zjgvrCeOB9QhYjG1GOZJnN
# DATA 4XQvcNUYy6UFc3lAS66XqTV/1NVUkEf5m1FZza0PVM3F8HaRNEsyVllIQa1hyl4TahJjR7LcoLQuHGR5T22tGlDzOCoehoMnGamJ
# DATA zGrwdoD/UcmCrdsJcdyIRtkJ5NkUXifsYoQw0KhRFJGRjwV4qpdHPDdQFCScnx8vkCxPqXmrzZJlzelZES1PSYTjWbox/jxjvIZZ
# DATA nnVofylcs1c2rF/OqL7RoL7NmH4FQ7rUyyU5YAb0Z9h+LoNwuSSpHs1D6ROz50K1TCrJRSwLvM4ZItvjDsZZpJiTuyzKvPFZPTxJ
# DATA BBQofVMb6+Yc35DjNsqh9jaBW+Yc3YiSSobR/mR3N7b6eYc0x8YasCgfpEIF9H6aZiaUjPxkuWGXd49iFsMQEDRhPOK1JUO7hLUT
# DATA ywuUZxiFxgtZ9yw0pPKtdiMaI4cxmQ2H/YhjEXpsmvAGu17kaJeOdulol5dIu9xkiNloSrORTXzV5v1ZrPtzG/cOeemQlw556ZCX
# DATA DnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCX1wZ5WanVwqB+VuRlM2q1
# DATA e88R8nLJyvO28MtaxavV6x7lm+dXywO/HHh+o/xurdH0Gs1BpVnxqs05riXd217EYQ79VtWrUEYHfrFJf7e8Vr1YC4q+X6xQ+MEv
# DATA 3qv5FHYzGNSrRb/c8JoNz680igHdUitW6fWtYiUoVhtzZRJEjXZ3kQ9YpWg3PvWDcjEoe5Wm75WntWrTKx80mm/Xqvkw6p1mt1FZ
# DATA DKNZ84Ja+dNipdwoNilSlVrRp7ygGAWIabHZOIWsaSK3wNHzm/K6TjzBbKnDxV/nSHgdLlpfau5EQIW5+HaDZq1WOwMtj+uvpuVJ
# DATA U7Boee16EFX9DWh59W6Uo+VFjW7Qame0vKBXh21taHnVdq1ZyWh5zUbN96NLp+VxtS+uNwzYuz/nm6aiwtnLz60AtG2QY6dJohdx
# DATA bipfF/1/+EMt/M5pawjLjZ1V8DcrlqdT+GzInjy4HWSvtgjZy4LZArKnHZAr88jOaZWhCmOn6p/tMaqwncbGgBnEVmwj0GO3WuAq
# DATA r2bfZflasLNqjTlxSk4Yop2Dzzn4nIPPOficg885+JyDzzn4nIPPOficg885+NxLBJ/jtOE0QlHbPJTG19YNaIwgkhxiuaGl/aln
# DATA 6GPoDQZ7d3cGC3wnleJd3ZG9RsE8/UimNT/38GH35iBfybjm75Y+SeIRBfAh/Qc+1B1jXn54Qx87z+JSmj5Fvn5448cLJ9JVADfx
# DATA WZOi7psdCjpUDX7SbCWnEO4OVq85WO0OVL8kB6q31Qt/tget2S+ZudIWcUSDnBbmfpJ0cbbYYz+hOWbLJAkEskZn+1mfz34ezijy
# DATA 3xes1b7sIPlFq7YvP5e/VL99g2PymZ/W6IdHIlCH0tayk6pyGI2ZxxFFIU2GEYRg+GitVDU+Aa/cb0xkEd3A/Pny7OR4ATLIZGtm
# DATA jZ3njNAzhQc46fXgmNYHmkX3EIFLVeNXzB8+30ZEfKGayIHcMLNOno1YzbM4zWqedwaVM6iWqNFlFcoJ1jjBmrPaUSvttcsRsuE+
# DATA XTcDsqREu4I1MPrJNNmfhOO+JSr+zHTTLgBgSePyj5UMjTV6balZLMYAArlAwWI19uvBfBiOOXOsMX+Z8u2FqBZ/wPLe0jdSbYRC
# DATA Cnq+SxAufhO2Or9o5EVPKR+9dHTh8sEsWvzOKJ0Nwqmolx+p5B0ioWPqxHse9XeDwWXIFs9YU2mquTMz1gCfaw0X+95AlKch8d31
# DATA RIRej3M0/F3su5j++CCapCzFhJUq5tuLLAyzjYphTAb8bEwNMrpgNepG1onOWdBUnCF4sMIAEYP7giWi51iT2bRMgsw7JukhrRXk
# DATA DY+M+SG9jcFRZgBIW1HdLAdlivKYHNj1RzWho0x9SgY0OXGUrpCW6gCwqHWlLF0qqAKxuJT3CALf0chj8MqoQwWl5ad6inpAeV8w
# DATA ClmJ6p21pCkWno60VhLPiCazdhsi+VwuzCRGNUkGjC+WcUA0jiYzCHl5OtOMjpdyb0byArPYHSrd1M1Qjy/O9MMyKNwExE1AFiYg
# DATA eQvTTUHcFCQ/BVk5sXjWWpqK18FMi344ZthwiBmGLY6dRkp3T0tBzolFMmpHq0Mq9FEkkxlL53FqC0BirBwcgp80E1zIvMSjtNgZ
# DATA NWXqu6gUDqIlSo+bqm1yasd33+SlzSze7aNsdsTc5fYsHnSNFp+KDDsaF93G6vCoBaDX6G1Z7WdgFT4pC0tZQPrHDJ5trrCKQJ9Z
# DATA MdyzyeKs7F6hodtKSh4Crt5rthDAKlWfX5WNEerl1h2mZ7WfejXhHjYz/LAGjzGWmo26j23LRDly52+nCao6zPAWf1p9Z2cQD9sc
# DATA UXxYfR91zAk2ZdGdb8jH7N5bkra7c5hybWvKarxtamJEWWNo5koXm4Gl2asz0pnlHE66ZnrKmx9koqryMZ8Pc2Au3kltugPZWSAT
# DATA 2xnfXvOeDE0y5uNtMhXKkdW7D2NmNXUjhglRa62Kl2CYpNPBkYJf4idYiUaKnddqhNcVj6YyBEYih4ldkmk/UXqioUDPtXgsA8VH
# DATA RmqWWi5Pi7V7W0lherDMlHWoDmpdbQbWt8jAD2hOPGDffTzp0HQxy0LMUaljAIrL7ujULAeeEuoWPlFbdKgnu8+rBGwb895KmO3D
# DATA pI1HqPeLpE5TUTxJZdFMUcC4LC4iu6xWsmV+tdbml2lykmE/geQntYv9yGQVvAl8Tz6PDIJLMrLkfUBjZsFjlbyYjLAj5X9SEDHq
# DATA zoUSJ7tVxB2mOfM0bDDGLepeRFaZjmfLjGqszSjVi0k2vQ0/jpjz8ciqVfxqqhCHFMuUHTHhZKBWT7VvBk4EbIMLoVUrK108zcbP
# DATA 8P7tH2X+wghLgNiTL+RcAMe4z+N2CEldRlfwTc+0TQZbtMl3AaJDn0btrkiJLgrkytQ2+zI1N6HWqYy0Vt6iMD3C4p4mwtEjZPOL
# DATA 9DDnp9giKTBe1oz8WVYwv7J5DXs3oSKmMXIQHbGbIKtjA/ols3CUd1ccfjS7pSbInrjMWEOGUA/PDiu9iKoWRcXagjowTuQkqo6S
# DATA tSIuKNAIJ3Fnab7lB2LZW2cPxOaKZMPd9xO9C04rT7MJpnanwSmiSlJRonV+l05jiL0oDoiMJTaOpkDz2iix/0tAYt7xH46/8hjr
# DATA BfrXn0/+y/FXx38+/mYRI/b/HH99/G3x+E8AgJ38GgCyfwMu7ORXdP1fj7+jv39Hf39//Pvj772TLyV0BP0NoGNfHf/p5DfH3558
# DATA Sf/+Fm8Ci4zeTGF8RSF8pcFkfz7+ytHEngMK9EhWfrCPp6NU6jMK9DhKxsxvZMA6D+3U9sRA7CZQPmdvIwYayyWtxHD5LvTRmbA6
# DATA v4F6kFgk5Nl5vJYq9hbMJWa3j44cTsz2oaiO4KppYvkCuVyMWDyy1nDf0LVU/7LIEhtNcQjQ9LH4KiNdNLlInlg4FURBP0xpOIUF
# DATA S5Zu0us5nNimpXbhTLH74aCDVcdIFsCOMkB1OOSd9rwEMuB1Eq+HqYTHXDiW+zOrHCDpDocRT34xlvA6YvyLiOkbXjeOpkswYqdW
# DATA utXWSa4tPTuG2KkpcBwxN7pfxOiueWJbD+ovxaLIVQ3oFzyeb7wYstVofkWDudRIOw+y7VbPvulcBkrMTqs4htUOjn5Cz2HxIZ9Q
# DATA pMDEUhcWFonWJP0dMNgH41SoSpy0aZg+UXtVEIF4hJNjOMansmQzlBgARjJUH4DXpWBN3YzsJNVGhvWOtgkAn0qw0Q42Ada2YjIQ
# DATA ltgFM+guxNNl9oCyBhh8BDsAq1fpEwrMxCOGc5xrE9WvAXZpYw/ZbDqJpcySUSeajFLHEXMcMccRu2SO2EYjzYYnMDY0jq/MyD+b
# DATA 7/ECTHxHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczQxRxNzNDFHE3M0MUcTczSx
# DATA 60MT6wSVRdLVpjSxXq8WNZ8jmpi97LwtRswPql611fi0WC0XfcqfRrXoB/VBsQaslv+p71eLgefXKp5frniNSrHh4S7c4TeBActn
# DATA XbfXajV6C4QxAL5q5ZZXoXfUGl6tVWzRhYrXrCPIwAuA8fJ8hN3C66qtfLBBvdlt9paAuaplC8xVaQUGzOWX8/WhXWvUoiUBBDUr
# DATA gKpF9mouVonaMjJYpbHt81a+VKsNr0r5UAm8ZpH+8v1hpeZTHnnI3DJn8eqE2KVId9aCoB80mnOkM/PAAumsfgZOGbcMwynjRmZx
# DATA yqgeNRrhBpyysFfNccp6lW6jU7c4Za16r5FxyrrNTq1dyzhllWa9Wm9cOqdsHE1PpZRhfNH3bYD5shxlVXaTlZq8PIYhbXeRBGZC
# DATA 1piz3Ey3FvzQC+hPJWCnYw7NJTkqIagIb+ZUU6kyjrWKme7Ovb1SY18gu/HmbBvxPK1BeOl0FXLxWzOE527TLjCH7HLILofscsgu
# DATA h+xyyC6H7HLILofscsguh+xyyK6XDNmlLA6Lw9UNj9K998Jpv9QbJDSxgdn34Q0cxqLU/wgmzS11jc9H4aJ8pWkWDFVqNWx9fnjj
# DATA 3pgmeE/hoowGR5QbNxH0TcqV3kzkwvh4WM/SuVJnrXgVCaQsILX0Ya5QHc6CBhmClGM3IR/SxgEVcwZL9P4cZcsdO9722LE7bvyi
# DATA Hjc+C17rGhxDZved9netp2yJgJWJ99Kjykv4Wtfl8PJzdYbvMoBb+ePWF0zamqsMZ0VsWY7U7BC5yukMCwJ5RhGQV6ornF396t03
# DATA eYLPunJah46rD4RCR0pvTg7CmupzGNIT7eQQp52j/dkA8n1adm4IOdGkBzX87mzCFTScDLX0vToTz+/WEbhHtnVMxi9vm9VR0JQw
# DATA yp4eFknbrMU5hZ/I480pYplgqXXAaYOeHbcFnKhsR3hxl2yy2aRthCdfkqOeVhjOrnJ21RqxNrtyOV0Xp+uyrUG1Brd1OXovfzNK
# DATA DtH9i+JAO9wXjTVIbqiBzb96ObELoGvxCoTaAaKv5bTheaJPV386gt5CpGRYjFvM23myvztHAhrxOlAG2lFBmG5Kf8/hkCjR1CVD
# DATA T2YYs7xtuYQ+m3oW2ZIjxhH2cmY/rpCzFz8EgD62YMsYW1xpsN85Nb76+axf1RcyCFezvCzOdoyxXceO8poIs6eEKU1wV2c6Nsio
# DATA U+KqHjVR1d9zuLC18fTXxHKOoKTWl9BaldNF1Mi5qluUJFSqu6/KXlMVT7XGaGv5Zpekd4kPJAU0/ipm6y0J4nwUKIvZZLVvW/hI
# DATA 6dMrxEuIZm/0Ad+A68luwNygWSslehqLigsPd+hxtAvq0xn1QtAqT2f7+xF7oAGM4JUJ1UEkE2AsAFViVWmMwhzoCICKgaZxCQON
# DATA feOq3UFAhUz5GfvjqWigBwOF4HDfMGKhQAXjNJWRvBv3WDplKvpDrOzsqa28kYmPyNFDmoijsUSdKJMkYllleBoRGS8cU53DALcp
# DATA 2+kFMXZzI5gzd525u9LcXTBtnMXrLN7VJuw1UTi8z+p70CzuYZCJRyxjtpzvpPmymRTgJBrGjOgorFLde1OYggvDDQub7c/iLnCG
# DATA 2cBIoVF77c4AIOThbd4EzkMTFgQOzX00rhumqfY98VD/U+YEYDybJDR0hFM95rIdPqQGPoMJpeyAcH8SaXzl4pCp9A8ppC4N1SY5
# DATA cFUtDJwsDQhxGfYcRawJ54VTVGiK8B2b2q7JkNFT3h6Fd8SAGlCur5gRiMRbcsD7mxSDU/Nzx5rhhY2cAgp5Gk06MfY75iCokuFc
# DATA MCzaZwkVKi9ZyXsLnC3uRtmbxtCuPmwuvosBJiBWwl33bjTlfpaTAdMmnM7523BwzUTW48MNYJ+sS+M9LUdp+nudyA8wa9PsHdX3
# DATA Q2WyIJp7GkyER7D+SAU9SAtMx0gNtVMbXWImvY/A0FMewQRTGy15ZJnwkNSGpR11404oJajwmcjKhZpuYc6ipzTmDY7WpfJ9PlJs
# DATA zC/Gl+h03uOdnuqQyGxSgCeZFcaHuvh5+qhIOTHgJ8p8HUGJT4l/Wow0TlJeqbLkPYqiJ0wJgVuWeR7IS75VVQutWJnjy7D/VLgh
# DATA UFuEg1g7isOUJ7Xh/ihJ43SBzMGG2Gk6348T6pg4P7MuiFvN1qRo9mnrMehCONGWm1s1Bri32Yl9CWTo91B99T4Yaq4hqq7ov+tp
# DATA yiVQou/nnOVos1TeQpe9BFL0u/GUZ2UT6rYgBClQSMWs4Z5TBCYvARb9YCDvRAfJqc0aF0+zupcAir5HHZBu8eilukZfl4sU3qJJ
# DATA 94LZyS/6/M3i4tBT09TG4vxXQHCOvzv+6uTXx9+d/OPx197JF0DU0Nev6fI3J79dJOP8M6Nu/oWhNvm7j//IlByPfvrV8e+Ovz75
# DATA BxXK/wwuDl37/uRv8QS96rf0y5/phX/0Tv4uR9qxYDoOjfMckIUZzGa0a4WRBc8vkB4F2YYqXOAed1uHgHIfKotqP2LF4CdwOAtO
# DATA eKpZiQwZ5UEUDMH9wXoCzrtR2OO3OPxNbo7J7f2q6TdWYVwe+kaSlnWLXHd6PA+bvxUjh7mRp3qT/tG0P7xI3A1vsqVpTx81vssz
# DATA AiD3eCsmbnfYm1NL7MJ5N5jkJm3MMbmeaY81doqo6TD3L4NwMlRLU9nkM07FFb2wh1r009m2lbkElRb1YpjWkekCB/cC/mZ9/Vtt
# DATA fGTt6Flhb9bH3BFv3KC9xaCtwTbbjdUvhy/4asbpixymNxqlNx+kL3+MlupnEm0G5KtrC5dBqjHpEUJyOp8Qvf8i28TA9kQ/GWoY
# DATA jFUmMtOlAQ2DXdjlhDIF3RApUsVY7iSzibApsvFVJ1yOstNLkFcc/GbcGjXFz43BoXGu69HbjNsp3didDSK9JZKXsOBV9NJx1Imj
# DATA tGDin7GLlaN1EIvrNaLONuxF06OcK1Clg3G6jIlmFHBHEpVPkAPUOECNA9RcPKDm9IFjoznHJvbr1djfZzG/z2t9OxiNg9E4GI2D
# DATA 0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0TgYjYPROBiNg9E4GI2D0VwfGE21FlW7Z4XR+L3g
# DATA uYLRmOXmbUk01UrTq9bKfcbPVGqeX6u+XQ0q+ezo9JrlYJF/UqMEVGuNn/mV6jz/pBZ0as1l/BMupXww1VbLq9Qq/9FvVbxKpUx/
# DATA Gl7L/9QPml7T8xsVzw98elfVq7Sqn1b8etGvUhmCmFMr+nW6pUjf6KYa3eTTA7X/WGnRoxWvSiFUm5/68CLXvBrdU63n0lWLmq16
# DATA eREQIxEqkglf9P3m0K9RvuBF9TLwPHNp7bS6rbCzLK0KPUOlGJP5odg1tXKQsWtqrbJVgWvy5WhJbe52onqndwZ2DFdkw47hNmGx
# DATA Y2qVRhhUT2XHtHvdXj3HjqH4NDttix1Trbc4IGHHUCfRCiOLHRME7Wrt0tkxA2oFp8Jj4DT6PLvVUF4sjotK3aJjj517Ffq3+UPb
# DATA 3G6w+ZAFeTqSxubN8GY72Vu8LBbGdVVasn5KFpaHpUqvLn9yoXnKojFAGR5FTe+fI9dIEc+lmMKEZeQF8se4RiXZTRhXtj/Ht9Z4
# DATA VBANyjCf/qh/tYXJ1isPiCtpNRuUZT7r8nPspRmxMiAHtXFQGwe1cVAbB7VxUBsHtXFQGwe1cVAbB7VxUJuXDGqjDUIt7XNj97V1
# DATA oxnDb3Svz6cu1GMF9IFLu1ZPpcyqVHt3Y9177bFJvHsH7fzDG/czNS8cVrHkXEaUw0rTBdPXPLPGnHxw54bduWHr5Is7PexOD592
# DATA enil1uSlnCp+HTUXSnNZ4OZk8TPVn7gAvXRozeHNh1H0hE84Sps9o9ZcNrZcnNpcFA2UKndbVkkoQ7T6oHJ0X4LsnD5vrMBtYyrV
# DATA 7gTacx7NkaLB0SVozr0zwqHmqfSwqVLKhr3cywSqL0F87jG7vlQayQRRvTnVCRo7ilC/7l6C7txDOUoMHyCZcirJBi5wKeXK2nPv
# DATA 46x1aATo0PJkhIPJQuYl9kLNJtEFq88pD4yRjs80GXPKANnhVp0Qc2qWMgxdwDTXg1gS9ZkovEjAQ0J17rA+90alTF2zOznSGZ2h
# DATA GsLBIbiFw4gl5HELFqrI0BgMSt67cc80hwJwD4PFtqhUVEeIysTr04+TCAtWgyN5kruXwzCV6GiikFKr5TooKu9obPDminY1TSqw
# DATA xH6gAqDWQdGU+tKHb3CiTsRDJ5Me7dGQskoyQOeKPu5P3eQIJ995mwGNJywFQCP1vMTP3Ej1MMJxQHWKWyatcoeMO6fLxj/nJ48d
# DATA ctLZ75n97iz2F85i3xYp+Qx1gHgx3yxEr+dIvhmz/LmCo0D0fOTxXt41EMkrlg+69nIal8GHzESOLhoOactBnZUMaW1S0NOmhzhW
# DATA ZaqDTPxYOEUJT1XmChK7GqQU1e5GEBtfn8jDoAFgC52GNt7zBrNhPEpmNEU0NtGIKnkCEZtxNBhA2h1jaF8prpP9NSp5P2mL3D4Z
# DATA Jth0DS2lPpmkCnPAPBv9djsab8FA47s4MToW78MuoiAodlR5qdZYZhebfHx+JOJtCEcptNTDlCXUpYVojechJKwn697Pbmgv9+63
# DATA pAWlZF6mvBRd8t5L0qm2/0RciNk/OtZ3kEHSvsBegvIN9dewDSBsT90IVXWWDZmPyYsuEmP1DM5Wc7aaPTI4Z+vL62xdzZx8lhKO
# DATA 7/Fipa7PSoCNj15bUEpI6zEc4QDabdJ+MudNgd0IDJhkJ5p2HJa8B5kYIE7hiEqbQftwGbLTILT0A9mnyb6DXtzxUprud4xnpc1b
# DATA yTLNQNFc3FADklMsjo+s8ctaH2IyCicTzRPiwyV4D7w+S4xEdcZxkXap1rlRSfmT8pMpT5b+MQMimiuc48CORByOPK3cT8lgYKVg
# DATA KQHSLJ5zNZHPr8qWAPVy6w7TUdpPvZpwh5m577D6jBFzMNBLozH8oYmy5uZvJ7uBW1VyuPqefTZ7GJnFn1bf2WY7jTWyJ2Kl6Dtv
# DATA SaqyfJDxWHsLZQXa9vNhaFjjKlxrM1qez3DSNU54XvAXd7zKQSsH5kBSvDPYtH5ZSucqNJlxTtwzCZiPseTlmA22+xBxjCcQMkW9
# DATA z8xW2GtFpclZEInRImZmWoOUhrFh0o3Yjz+FPQvDT1twglKynYlwQBqpzoiFhrSRPfV+QQNuyfavbuhL9cw2ObY08kkxWaMlzAB4
# DATA xXI3NyJ6xnK6ztuyWxVPVvm2LKFHq0tIV2MppEdj9sHmS4iaMXck4nEH9gVamX2yf8QNGnpS15XVb7EDzRoInpdVEJFaTaA+iikH
# DATA Shc7GJWVcv6ysVNw/QvmwaYF8yCcDFhUNhwMdcE8SnoMYx3RqMaaqYeY5NEIup+fm5W8ewdJjJkx5b1x6xds1zeXypj6F0zOumqW
# DATA iOnhucvDjviVlUfW925ZHn+9ujx0Ly7l8ddksCx0ZLNOZzZgNVksAqqThKpx6MmqYulRL8UrCTiPTUNGyXubWtdRgYqQzJAkHojK
# DATA 8ZB7sWQ4FPlnMi6GwhKjn2LkoFkvPn9BZSm6/sX0cNNiejhrt+f7s9dZxFr1ZtHok+Qo68G0GFfJ+yCm6W53Rh39vixFGflkvSqU
# DATA WXhgalNedcKZ0PHOXRZ2tK9/J/bmpp3Y6/GkyzsGRnAAUeMYWY2nL4rX/dkw7haxUMgS46o8eNRJ2bCHtNAUlvkHoeZSZ+v8Nm8P
# DATA JWx6OwqJjCe1bQJayHAPnbucFhN0ptLK23+yjdG2/8wVyfu77yd6w6HW4BaTXyxuXvpnqGVIMxZkhy5ltXB6OUy059rjlbHQ0n4S
# DATA 5VBo/8fxv5x8efy7k9+AVQaMGX3+1fHXx/96/B39/TvGo/3RY9jZN8d/OvnNIhjtvzJG7avjP9Gzv/foLw7w+JsChXj8B/rG6DP6
# DATA 3/fHX5uX2CQ1uunPx1/jk+Ko/SuoaHi/vPf74387+UdHRXsOoNxmmwNveU2mhxq7asjcEC8W8mqBZ0a8zSqCiadZAICGwp3AMjLU
# DATA AQicAR3oGHQDRXSlejyZ8p4xPNeTJSzjFICnYy05DcryaApi5zt8mu3r4y7iqulp8wVyeQg1Gi3CQbKfIb54hyG/fJ7DfasXZ930
# DATA m/HUwndcHEMNprQ6t4EamsgIztng8Gmnl9aF89PeEwy41ybjAju6aN7fp3HHTC8L2shKExyGQkbCkEUy0d2pPa2Y3yjS+FOopERZ
# DATA 58Q6XwWyqWQ5chKxZ5EJs/qYwJCKSPAaGKymC2y19fVytREz18qeFWBtffQdYM2N/xc8/msI2xmG/Zdiee9qhvwLH/E3GvC3GO8v
# DATA f7iXiphPuhnlr1fzuQxuWz7hPEhyhhjomEl1+wghFeQM42Qmr5K4TgXolA5DLHyZpTdP+qV2lMKlFU2wNMmJpoE6O7agoteNe4bt
# DATA Rsk+8hTJZENm20SZa7ytBkdWyKBgv0TUeYKxSaHJuI4J94pPDfNOIKHNxSnvoUqnQuPipdkonYqpgHzJLIc7imIGetZ0RiEMw9Gs
# DATA h88T20hQnlf4CdimmRwVk5FDtjlkm0O2XSKybYPRZaOJziYm8RXa9Wcx689r1TtwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsD
# DATA tzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7c5cJsDtzlwmwO3OXCbA7ddG3CbH1Q71fJZwW1Brx71niNwW37NeVt6G9mqXrXW/LQe
# DATA FKt1r1kt+tXKgP6pVLxm4Pll+qXq+RX6VC9WqoN6ywvqXqvsVRqfVmt01asGXq3ytu+3Pi02i9WGV/GLwVyWRq1epdueg575jVq9
# DATA WlsGPWstllyl7NXKQT9oVA6q9bfpa/4FJqw8ha1CKajUA6/hF/3msFhreLWm1ygX/QZ9qXm1uldv0peNI+ZXF2IW+IDENT4tVqlQ
# DATA i8iL+nsUAGI7qNKFHC2Od3LmXxb1GvUVmDtVgTvxhE/YPZVKX8nQb36DQXKsalDPtwATLAUAw8aTp8vIWk8ebjbz1b7X4++6/2U5
# DATA VBZ/rTap3lAYW2LjuBlpbJy0SAsbFwXNWhDksXF0U61Sz2Hj5kBygo1rdVsZNq7WqQdBI8PGdTuddi/DxrW61VY5unRsHNrf6di4
# DATA qjYKxCTQz6zgxyGZc/7F4Idejf5U6U89+KEdxBwv7p0hTSWmBWwFRny991mxg77aMbenSUG5fGfemSfunkLz4LDAq2QrVsRUNACv
# DATA Gn+26VJBqWblhVed5IPx9H6KnEFi5kvYVa1dfNrLmWfaqUyq0B8/0CY/+4riKVlYnRzITvuwqV+uLODnyqv5cib3C3YOrDFFTkkg
# DATA WwmOI+c4co4j5zhyjiPnOHKOI+c4co4j5zhyjiPnOHIvGUdOWRz5DiAeUfh7sPc+vCFtjhJ+U75DEYazgU3MD288DidQoeVHPLkZ
# DATA zesmX6Bq8SY20+34uzcpNzrD0of03+iedUr8jZ/mj+Hxw++F036JZ+g7HM6P/FKAELLjfUsOjWfKt5DiMt2+Rs1lx1bcIWp3iHqT
# DATA Q9T20SZ3ltqdpV6jl/xsz1jL0eCCPuu75KT1Q3MuUOpIIa+sZg71yoFVJcjCZ4lhRx8qHWY5yRuxyn52eHIcHmEyLYcnobUysk5O
# DATA bqyB/KaoHreFEdUFgQqvDk2Hjo7A6R5vonvcCdNZqGTT8Gn1nehSKWtx6wfycfW91MF2k4Qz+ify8XlQQM7yYksRxPurRRB1rooI
# DATA Ihllk6MudIjC0UGYZgqIODlJzQsK4p2E3Saz8RjnnrHRAIfRvInIQqbAc8hhdvaCUVOLSh616hhHh+d0dHg87E6OCl4UpkfcUM6v
# DATA eziXhiuTqLTq38UphpqarHSqYTtMZjAjs7LpzNI+1dyIRXJxBl2OUIciV81mTmZEwKqEXSIYBhRUH9w7dBGZMrXSc+Dj4TPUD/hL
# DATA 25p5ci516iwBz0HBfLBxwTykql6EW+UIGuCWcigfbC5QiYwjbj3cbHQDYZAMCo76IzQcrRuKc4RQrIJieDRm2xAZbqlpiOAA1rZk
# DATA fIsH/WTG0qPn13fNJeXKSunMndu7m3Zu78XYOQMNj9nEUkamCQrN+bArcJqMddPpxZMhxElnY08VTDJhCTb+VdRLDilRk6Qt3d0k
# DATA wlfWDZuN+mRUQd3AlvE4T5HkYn5lJWINklsWyePVRWKGWymTx5MwHoheSkhmjSkU+j6FcQL7LZEc7tK0B0YeqqahYU5C1RyUZjVg
# DATA wlppJlOSyMTeRIRlcCRqb+cumHz0r39bebRpW/lA5qQ0QY3HVIVNwaB2w3KmqbtsEYJhzcM4T0eh6jFOebzHNB88WmzMVcisVDTD
# DATA lUj4lEWtUbrwnJ67KOZi/PJqHb8IciL6cefdct6tTbxbdhVz3i3n3drYi7XSCXY53i0W3jIAvNDbTxIRxdO+rWurX7vO94UjDZ7t
# DATA AVtwagndFBtG1D5kfS3nbVLLM4xmGmH/PU9U1ULpTme4q9xeumHKpBSlKKGa501Xll0xrp8K766doOdGLzaM2UCq8LbqYchbXvVG
# DATA 3mjMW69L/moHGa8goZYnqlzHRrUs7ydTN5qY6QcXXFO+IvTC7une9nyvM1ztx/JLATsQKLA4mtDdpSB3/4IvS1lYxlEom24oiDe0
# DATA fOFcL2uZSSg/igIfLtKpkt1XtumSXZImHot5NqbxcCob0m9JEOc0gMRIwWBktTdbzfLxRNyvQoxFP7CgEj1gvcaR9tIWZMbANhx7
# DATA RcL9MJZdV9gSLxgpmj2UPAO5y+ppyeNCK/DgZwFZWLwyCxJ6lam2jvE6WFPjeCQYK4RJFrGRIMSCIiuo4dAYJB3bR9I8RZgvhAKl
# DATA vYqYzvbBr+WdAtkappq2jrQEJetVZrKTM7ZQjzyzXUDviRuzDaPxssjqF97wzIYaZ3o603MT09PZmi+urbnSOryGatV8osOcLlg0
# DATA wwaWGfoWzE6OFSjkk0iWCVNthWYPsewSd77XT936+ku+8t9yTufuq9SDzjcsfSwQ4ZojXE054WedWZQL4YC/zYtwzx/Xk2baSTBZ
# DATA kHcdjTpifhv9q7s/WTjtxzv4qBAXxM2tp/gLp2UDYfHs2Iq2x+bg4IfhEU9foOdsDLP7vGQnk6ORWRSEP3GfQhofyfKizJ1AIxyH
# DATA Bzx3KXkPeTlrqi0odY+yz1Ar4TIWZxwbPPNrXSHWw8lK07SOjSrBfGV64+l4gFDT+Cm2rssypFTvK4d7XLnxlGHKqEIdRIP9GXUX
# DATA Nqzsn0++PPk1Y8lAEPuGP/8J6DLGhv0eRDH8cvLlIqXsfzU//ur42+NvgCL7N77w+5Mvj/+ESwXv+A/HXzGK7Nf4jhv4dSd/T38A
# DATA IvsdvQ4gs2/o568YZfYtBfAdfjv5goL5FrCyky88CuMruvD3uAg0mmOXPRfWIdLGUy/4Q1iuXNfe2yCShpMnWOULR1EBbg+alU54
# DATA 7jgOZfqDQYZmqDgqzWtI0MvwZiMOjLXJZ/GA2ajUokPezUkTy3AqkNQIW/WpM1tLLROYdCQDpYOW2bai1WFcNbpsrlQuj1zWjeUc
# DATA Zmru/LG6whV1gV6Gcc/cSZVOauLkguFlPM+PU96AgObAO8N0VB3BbLNSu3CKme5sejE/Fw7EqZR2+lF3JttEBsKOh+QHg5y5F/NY
# DATA 7dXzg+IwHsHWDgdUubGP5I729DI6Q6ywSUQBC0ghHqELFjNQWUbSJgcG37xp1Vxt4uSb2rPCl62NvKOXOQvgwiwAzS3bfuB/KRxE
# DATA VznoX/SYv9GQv+WIf+kDvtTHXOJtetm1aD6XwS3LpdiLZI6eikeKKdxe0svv2+NsmPYplvu8boJGF2OfprGMGHE0DMeccHkt+ig5
# DATA N0C1E9QlLLVoZJLs1+QRV+q9Z8TZ0g2xZZxzqlJ4lB0zvE4GfABBxF12qA0DKoIUsfS6OPCDlz8ZJYdyOqKrNpcCGzWOuKj7yWwC
# DATA 9hczqOJ2PEBWwbpj0AqNR4ybgrEgGgiM5zJnCBTIaZQsh085jpnjmDmO2SVyzDYcaTaa8mxgH1+diX8WC/+cBr4DmTmQmQOZOZCZ
# DATA A5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZCZA5k5kJkDmTmQmQOZOZDZtQGZVZq1oFE5K8is1wt7
# DATA 5ecIZJZbcd6WY1anPCnX+vV686Daqr1dn0eQVaJ6p7eYk2WfsrLWD5oN/lwFZEx9rlHG8udm0/Mph6u18tBvlov0r/rs689zUC/K
# DATA +W6vsgzqVWkuRKESUBTKlU/9RtnzfSDYvIpfnvpwGzdPw4c1grDRWfqmoL6AQ/MbAbhkXrVSbNU8v14DBM0PKOP8KpPfaq1TXtep
# DATA 1tvLaWUWRK2I6UAIgX6p0V5rCciM4pKBzChSBmQmOLasBdSqvUZl4/ytL3lVpdzIXlX1/Ut8VVWIbPKqSr1xia8KKnaqmuVLfFWd
# DATA UXQ6VdULzsCtoHLcpWmonPSOFlSuVqlXm908VG4eIbcUKhf5UaMbZFC5oFuPmlUDlevUO1HHgspV6b3N+qVD5WR3YVGWGfQwV+UZ
# DATA hKdXp4zt0hTzz35mHgr3VkSdeRwWFulvtWX0N/g/GweHhbr4P1XIw3AzyFupsc6tqadnWaDzCyS2ea/LZ8GzqUomFw6LW6xwff1V
# DATA u0kdWDfv9NrODvPYXYulqtVgOCur1thzC3HOT4su0Tp0jDnHmHOMOceYc4w5x5hzjDnHmHOMOceYc4w5x5h7yRhzqAvxlGb4kxBa
# DATA 7FTB7hjs3N7dz8ycZJzucT2RXorPL+PqR1bLl4a/d9c0+7i38xf8qGq4u58pLp1WLoIYqpz5YsTRmLtqMS7vfC6v7s5k7XnPDuhH
# DATA grvDpQyBx1w6WdKx7y36uz/yg5t+gOjo0O5KAO0ZzRdRqCZmLDfLCrSjKOqm4N3pZwDJExmC1Ggv9aJD6UDGcipPxL7oEp9gzCUH
# DATA GY1TjHvarJ/gxZJVsvi0wxO63ZIsPuzshIWDQkyFEN5UhvbB7o92Ymoa5dfq5dv+bqGMTV/c6rH+tDfcu7szvLvn12rl1z688T5V
# DATA ST5iyaEig5Thw/nUGyQ0Zx3eqpd3f1ip7dIMrMt6VjuVwoc3yribH9PPDH9INy7edCerOZLlqAE7KcdaVR04j/Y4fjtIPaMG//2L
# DATA f0LGpndw5ebessLciV/NF+JrfnC7rHOTQ73z+W7pkyQe0bMMLpRIq483l7yyF4/itK9EUf1AFyZOy4rDRQCIPx1BZUJwAHieoYc7
# DATA cxWmqGvFrl0tqPFwPTLZskuRvMMFTiVR1LMKev61dSYjtzw0niyczzAOkjGkDh1r5QwtbqFD1mxFXenMvIsC1+ehS9On6GesOErY
# DATA j3SY+iEacBGWwTTqg2hOKcIpRaxXirCOKTq9CKcXsbVexEqd0kvRkXgwm2YNgHdtaU1PGdmNqMR1lDG6Ch17MVZExn0iVsyccj0u
# DATA Zbr1+n7TeZkLRui93LqtFsyVcP0KPXo14LIi/RQny5mHZIS9d9TIe5qSvgnGRCm7kinp18rLpPSrtpR+o1K2tfT9YLWUvmXQIPoc
# DATA cZqY0KyKq1VeTj93s5VvdhALavkcs7vVsrY/Vuvq1zieteD0O+scZn1JmAva+/oAI6WbDyLeVUaxMIPQcuhW+UXlTMaEwqSB05Qv
# DATA N+34mM+EXDm9l41nPBTKBOSudXmuQC7mtQ8xbnKLt9+aXb2cl8rBR48G2gl1E7k353/K8J5ZuaykI0hPpjABzy8S4V3490TqRhkr
# DATA 2pK3lTOMxkyXJnSW3Z/r5NkMgvBH7hYlwEtVmLVnIDnDehoMN2AxB80gWKVBkxedsalgi/yv5ZwwycDc/AEjoV6hYN+WHoJsCNip
# DATA fIPnX9wib2G4eYmbl5wyL8nZn25q4qYmp884nqnEHcZ4VHAdCWTOIFO5e9NMRAR4wJpPpq1R6YUpi1xBcIo1x4wIVUGU04ahOC6N
# DATA EJoWa5ifXMyhF7DNxsZ+C4/WNsCEr/mBCM9FQpiFqxTtmxJDFTo1UxpmdFH2pJ/OEM19/m2WHtGYO2KmFyVQOouCghDJ9EgPtAyk
# DATA 5+4ifaIDHfeTabI/Ccc8VI8jGNJK3jeesPSYJDE/7E1Dxiq/l0xEWVeNdfNwU0EkW5afpFbMEQuHxh0Z+rZDhUHGNkHVsYnvHqtT
# DATA h0CRQx/unvDTBCvRD228KDzkIAyw1Bp8e+tiH3fZqlsb+XnjUVJgkAICEU4NQRgq/lMDeu6wIJzCX2hN4kxZT1i2ee09VSxtdNnC
# DATA J7B67VDq75o03cMO+1ECcut8ssRMyHNjF1QVTUUms/AB3PvqzchXMtv6IPgqZINkAf8AYC8ij7XkDsu2wagpoBKNJClg3sF7m8xS
# DATA lR8q4Jjy4d5BEndZkppV2gBQkCylASphYuwQUmtjPunGu1OWT+k51n8jNBHlAJdJmY4zFtRzwtVJT2Zh0KEbDpOuNG4UHl82ZeXp
# DATA w3NJrwefui47rWEtZVjwxrM2WSjWc6w/x40w7MIC8iZch6Wy0tjF8GJ+pQcSOw06ZGmn1CbXJfER0OAK7jXFIGIlEYQyeSH1DDG0
# DATA vai7o7SO6fnebDA4UrwVFVN246RcUSXdwxypkJUFpU847CdKHZE6SOwEpSKe9NEOpcDQx88jasUwffHsaUcLc7b0xmrQznR+oU3n
# DATA bVlhz1gd2t7zvx4W9hgjgYZdslEl9X09Lez6qEk/F5KqpxEksn3/muV1kVCxvEL2RTPF5hXHlyLFlPuN1bxRqLwLjYwgqRGpmDXJ
# DATA wHaHRmPdid19n7VLhCtGUxXWJ5ZJE72Pfsc9b8aZ5YzeA5LZI9jlQiOjepPdKzMT2LSyOz2BhRdDiuxI3XQrGaxqnmIvw85F9eWp
# DATA RbjMwbgWEwJXrCE5L+iPwwJjGeLxBDU6jUwzEwXn0ExXZZsNGfZD3EV2bs7bSjY3RIttLXS2tHkKKTk1Y1FybeAurLMt2HovmpWX
# DATA Yc0Oo7YSv7apZv/L8dfH/1I8+dvj75ky9s3xd8e/Z7oYfTr5zydfHH9lE8ZOvsSVRcDZ/4nLx7+jh79mRNnXHn35ii5+Q5e/A5ns
# DATA +Hce3/MHZpz9g9x38lsFMvsKJDV6wZf0728VyIzj8xXidPJ3YKAx7+z3x9/TD3T/Hx3b7HmxZaWRo+Fp8XVesjLkTawD0RxO1MV5
# DATA 8pZQcFO0esSRWvlPobLIDHnxHiUH7OUJJ5lXySIhonmsRZm9PR8NhzOzbdqso7hqmtmSgrk8opn4VNKFl6vr87fLDgJz98MopRGo
# DATA IwM2F9IFo83EvSR6/nCtyMIfUwsc2Gyjwrtwrtk9z9I7z2YGpgbwojGEdGYDpnC0j/A3TlMo9xyoJxJBsXPuP/gp3S+a5gXNqdD7
# DATA XQzEhO2fA8CLPbo4WOCZbVgzV9s4i83uWdHNNkyK45w5a+Cs1oDGmp3NCHgpnFpXaABcxvi/0fC/3eh/hYO/1M+FnLBQZ8+kBV0G
# DATA 2WwhkUw3o6xKF6MFxpksK3tUPVFTbwvoqeC9/fjxg0cFdbBUrQxzyfCe0QnZD7yyw8nACA2nREZTmqiy1J4Hnad6zN0Ub2aqgkd5
# DATA DWWwvAGAlMUdYM4yIyAPOBtPoi58I3mjwDYGCtxM0Vl4MDBGHWUesFUADpWYh4Kc4vin9JqMbsZOlfQo5aOU6p6245s5vpnjm10q
# DATA 32yzsWajic9WBvLVWvxnMfgvzN532DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9
# DATA c9gzhz1z2DOHPXPYM4c9uz7Ys1atVa+fFXtW7TV67ecIe7aw/rwR+owzV2UeU8KEtlWr5A6L+fVKPterwnKSbG/mMq7bjIKoN4dv
# DATA qjaDQFBd8/immmSxFQ95t8RD2FdZPKrzh9YqWTRq89i6ZbywusUL81tNw6DKEdL+qtZt+o3qYs1p1qjqNPtS56zkhfV2qxMu5aet
# DATA S15FSGmXlLyKRfPaOHn00IUlryqMr0tKXlU9vVXy6KFzJa9aqVyLRlKtNi+vkVTr/jkaSbVZPncjsZN34Y0kl7ytGwmSd95GYifv
# DATA whtJLnlbNxIk77yNJPCb16KRBNXa5TUSisU5GknQqJ+7kdjJu/BGkkve1o0EyTtvI7GTd+GNJJe8rRsJkne2RmIDW8tNrxYEB7V6
# DATA v9qqHRRr9WHRb9W9Wv2gehpAdXUjOAsNky1dQ8Nko9miYVbb9UozOAsNsxyFPd+iYVbrUbNmaJjtTqfb7Vg0TD+Qny+Xhqk288rs
# DATA znL2qGU3w8fkCTuZ6LZTrcVr7Eu2TeRCxfx18Z75rQqLS2ZNXjIrNbFVRhbNcqGqBfO1Idd59Sz/mJ4FLt9smN1Ns8n9STjMrdGd
# DATA llz1zJLl+cUb9Er9Qp4v3p15EVftkJQX+VJE4gpYCARLDYuoT1Xt8ssFrVYLHpjt4J3sMVqSKnYbLvieF7cLreR+Olqno3U6Wqej
# DATA dTpap6N1Olqno3U6WqejdTpap6N1OlrnBdA6F9Gc+3FbARSxOgfTU8ExNYOKrtzyy7Vm0Kjfyc1Z1GN8eBiPacQhGeazMa7c9PFk
# DATA pXZHsTHfUMfYoR8wmvYHR4ZzxYhEignVqzexv3+nwljEt+LXBan4Ls6Zyynl8WCWehBs9tSL+FkVpVXP3/MqwQ/N2zKhHZmXUh4c
# DATA RIzq3KE4/Ahr/LvLQrJZhtY5UycI4wRhcoIwi4eOnTqMU4c5uzrMSiXly1SN0Z015CCkvaC4WMkBG214540lIXN9dMyuAmgoQyWD
# DATA PmQgYxUOvnoKSFA/mevm0xyyDW6EpSBB3+II8k1lfafBCa6mCZrhHCxB9Rlhs2DJGIOiToK38zfx66cBEa3gTFLsayY1welpqWyR
# DATA DLE20APAKyomwc57p8dXP2ciay5YMd0s0zeMqbaDuJ1CKBGSI5ndQl3XOI5Oqy5ZIBl4Mrtkot44Leb1NbFeCfkzXYCeMvF4qAr5
# DATA uYf+LSP9GQsxMr0feiaqY8Ly4ObRNfI6sA24SMMhzwF4eYYFYdRcs0OTKlaLZqgJ9kbS9KbgHfap8pFxONmPrNBU7vZ61Ne2ZxP4
# DATA NvAcTa4mERSa4qkW+FH+apl5pCzLzUpMVKWOxEBmHUy7npW8+8mQ3WLU9RWUWM+oa/SfMtElNZnryhPhROkiZbZMBpkdUrxmE/at
# DATA KvGhDaiBL5pSjGOeuInAiomAs/lfCpt/W9LJdVGKtHdKrEeevBXziClqibweDZG4Eav2UNsaRmvZJ89OXvL5Ulc7TV16bo/HZYBP
# DATA FgU0Lxp+skyHdCkAJVd2ekuMVORlgL83Yc9rE2HpHazqufaO18W0NobGlnLfivzHuMqYBQcBEhGNz3AqZa7MzU1wmI+yabfGK779
# DATA +L13C979R48KahyW9sLDgtJyB8RS5kUitDiGSmiolVRZqZFKwch+xmk2b9BgO27g8RTD9hqi4iPpDGTD23pY5D0rEqoS6xTdgxLo
# DATA SMmjcuw4QZSwbgSaXzTqQBF0FFH8lB5rgWovVde+XmYTeda8KutaNGe+Azkl6lpwVqxpHW0FU2SDWx0wjMSfITBSmP2ifc8G9ORI
# DATA SWKqWJa8B5pTg5jz6pjuyEKvF8aD2WQdzfKhBIOFq1U8y5fIArf7a2eDOxt8qQ2uKonzxDtPfM66W2m8Xx/9dq7TGKkznHPoiafQ
# DATA eODFVxOn2LiX8CCZFx/XLvR5+tlsDJxgyfsZ9ogfGUQL3dGddSAiM8RYbKSNjb+dicZs72ws5J7pFkjzxNe7r2rD7xGOeXPDhn5F
# DATA qgDYMuNQfcGrt4yVOJXeezrBRxHmxqs64qwne2OS0BhMDbu/9IafypjeA7V5xS0fwGRDKkWLm8WmcestvPOWfr8MRvPRUIaqMuCM
# DATA xcNv6t79sdqcyDW44GFY6VHfn1CZMfaTqtq0y3eqMaLgyWBc0FLb4NwBU5z2JdyuitaKeLwXjqhOdW1b0ETmXiaBP/e7RME23Yz9
# DATA RSU6iSDezYsH2vI6PSI/iyfTGRTVWUrcioMqYDbzuLaypDz3KZNkYCLzkzErqpgbqJJHU1ZJH/PgSRk0GOiqnlrxuaUK6paqdCu4
# DATA 9Oux34+0nZflvZh8YXdIg76e5WRsH60krkjtaT+ZDbrcLsWcHcHyw8ZzTK1EXV0KuOSxfUkW8CA5GnIQZJ+DZx1CHN6SoQeL/pOk
# DATA zQOnkpifjZiFqEJaBwQfJYdKr1ybzuG0r6P/wYTl7KneeyxuIs5uXm/RfmN2OpM1TsGE2tuMXoo6O74HPzAjNbNxgYQCZFHfzhMj
# DATA kOpHcLDTcB6N9L1dxXrM1gbXJeY9cUWr9IQing+/unHvK886IqbXMzKuQj8ajFV/JgueVl/EMvg0UCY5qMI4Cp+ghKXHRN3DmmU3
# DATA GuIF9gxLgRUoFJkPMhYercCemik7xgafm/VP1M94uCFD/MWy7T///KPPPxzdeOUHL/p/lPXR4GN0GPFoBqjq+OjC34G1y3qt9gO1
# DATA bjz3r18OgsoPytl/Pyj7fqNc/4FXvooMmKHN0et/8HL+95d/+ZcPZ0KI6FAHEnd5nEGluJHyXuQiYz+yCuLdf/cd6jV4mZPadzLo
# DATA 8hI+PVCisF4RqRSybff5sI3+/gnZh/pzkr7Coxc6/UHc9tTlB/RV3zIxD6aztvLP6Cs4koXhQH+fkenyyisfPLz34MEbD7GB+saN
# DATA G6/wGZtX1AbLnuyrZmfTDk0mu9HtXnpjl3cz4mTIDTD4blGveAtU31udQUwzmBt3XpGt1r20hHyAm+/R0aizg4cK3g2arzdvWDtQ
# DATA b7BTqIjQi1lu3djd1f6lUvQ0nu74u3demd/3mY8anyP7WD1Eb6De8XDEb84CijrIrYL3cxWZ5e/+qPCK53mfTeUUyW2ftzsUhuHT
# DATA 12c97H3069VmrfCErMxH8f4oHNy+8eidt/7mnXffvVFIp904uf3zG3SdhocbhRvjeIx/1PePPt9V2aM2pkaTCQ09v/yl3qiacoD2
# DATA BV4sl42vq7NE9hDv5U5r6ee7GAumiTpWofJfR4MffI0L6ohfgoNReP1fyOGhUpw+CnvRO2QX7eOQAm4vIb/uYyV7F3fOXfNe9crL
# DATA Lt/l0zZL06CvqLgewpDZUfGdfyPdn53amg/K+/wVVOJXXqEpNNyUHzPdaCcepWMahT+WQufJ/+5tFDGygFfQcQk2AH8osTWRYgq1
# DATA c6N4Yxc/DKLRjjxICQn8Cq7hyUlUwn4C3ka8M7nx83vF/zEs/qJcbH1cunX7PxQ/unkj/0L8NwkxlfsZEvYGin/nxjujA5z2sXoS
# DATA fubGLj+jBuI9bum5xOzqRMgtXFl2qOZPP8ZJXYppzfuRhw296p/1ceBwvehph2zdVCaSKgawNydd9Aboj0q8+2FHvRNV52Psr97Z
# DATA 3c3laUoxnYajDqoiP17wcHrAZKe6ukvVzvM3yh011VUY02iiYqev7+l4/rz8kfygb8Seb7mJDyXeeKdLxXJDPR6NDuJJMhqqveH2
# DATA fTSd68X7dO9nn+/KlTdGB3IkyE7qfCUIiz2qAR99Vq99TjebWOzqSmNljfXyueyxftlVjec8mYTT0HLAhb9isi6dRjyycyB7xWIx
# DATA 8v0FHL3lSN4gOw9PSzB8YTJ/4Wm5PHdp74basyLXsvctT9ZPR+lsjOGKZhdWNFWi8B+f9vyYUiY9Be8Y3KHXFDx/dz4xy1vrxx9Z
# DATA zfajH9GTOLV6Wsx0htvVh56zYsZZXqLhMRp11QFU015nwx0UMm4p0WSDujc+54eyxzoEZQ8/jZKvBPUNmu8bVjSWNeG/wtoSHBve
# DATA UHG8fpx0nuB0Df6hykcPTo54+lSQ+XKH6yNOMqDg0CkLTI9M/5IKEjuwqO9VtDzYMpjTMr1PLRLdEfoZXFJ65g8fNEuGYrqY9kPs
# DATA v5Lmanq/PYrsKOKL4shSpkvpcQTbJZwc/ZiFBZPJEQvbxU/3btCLR2FnhgPlZiRH501T1a6+OctAKrWPlRXDvaq5Zde75d2wa5p5
# DATA RPvME3QnSVoCIWxHh1PAlZ98/MHDn7z/7n/yfinf7j98495j/eWN/+H+uwWvnADpYcLk1NHPvS6Hlr2CuqdDiTw1tygc5mujXFMD
# DATA Jdph6RMquB1VZW5y08xeMrUTzhmteGp7lpVYogLb+XnuNvx3o8u1BN2lPIVPRXHv4qPJ9VKW63s47AXrsoS/ajQg9aOnhcWgi0VV
# DATA JTh03V/dxtPmG7/NmNPycppmF7uTZLx3DxbXsnBTvURD9uneKKH3HBYx840BkkklFCq5IkruBvdopiB3lwaIWFIVwZPa5tWh6FaD
# DATA 7zBT9ICPn/FFGdj5YD8qwFkwnU2ij2UL5d7jyUwdvNYfxfrcq5YLsm7K13fzBWm1GFWo2oiCn2q8k799s+FKhznXA65soZt1k2yJ
# DATA eTH7xKZ2Lyn2hbLo5+ujVf3YKJNMD6fTsNO34/rRYqkt+2/TPPfXZro6mZc3sDfP7w+7n/mFQCwDtqFhd46mO+qbspNvb5G31iRT
# DATA IrWQvSwHkL3E/NrDlo/BXPdA0TYZuxiNNUU0GUr50DDWifLF40k27VlP//iNn73/03ffPbXk6EmaJS17MiuvQBfXmxBw2FUzAIxE
# DATA O6oa86QIPbeeYZfuTfbZq/+Af1FFJ7fhLN/H/z97b7/c1nXlC/bffIpjx7cPIAHgp2QZCuymJSZmW5Y4JGUnTTEokDgkEYMAggNI
# DATA YtPosuNOJ3fiSiZdqamprurum7rzALJixYpjO68gvcI8yayv/b0PACpxumdu5962iHP23md/rL32Wmuv9VsteQ86QFWEbhiT8r2w
# DATA CKOoDonw0RpQDGUxqUj/YNVcOuEwbIrbKBllBsvVpD+VhH+RgiHS7ENMw5ls0D8IxKob+pac+Is330xI7cwpNaiwWttgXUvu4KHd
# DATA Sih1T4LeSz20Uh4mcD61BiDUeILIDhn3N1ALS2/30Y/bUOShtqEf0POjzvA0a6e4RkBozSaKA02Q3xpJ2mziijWbKXeal+8/qSlx
# DATA iFHsp9k3Yfabz/63CgLh1WXP/odWwf+y//0l/vetlxbH+XDxoNNbBNEhGZyNTvq91YWXX36ZgDs4Xy1evvDFGN4x4I0vXlf0B5lK
# DATA eqscuLaVGJWQttXtAluYYhXEa4qra+oX+jSpv09aOdoG1c8O4oMNLSPgi9sT+QZR/zwZjzpd/Yt0CP0r7xZbIWE+tEGyNbTtkb59
# DATA cnQy5GR4+gHsN8d4Sb0fD7vQeWaiagjwjPRA4DF0j5KwIj/maefT0xykckLAfK/bvA6la1B/koMzWiK9MCS0443KMPthJleBODes
# DATA gOa0buq7dwfHw1Y7exeBD9SHw77oIwqmiU8udCgrgZqUG8sRc9rIQFQxqUowPrikqh4f/pbhhhQeKmEZb0gJRQfRlByq0rJqj5WM
# DATA AZlNxQKADj8N1mT4GyMMjBkpXYqaVpouv6p18mZ+dor+MiVLrqRhps/+9dmT5Nnnzx49++Ozp88/ev7zZ4/h7yfPvkye/yP88ftn
# DATA f0ie//TZk+cfwrPPk+cfPXv67Eso8vWzP0BxfPHRsy+ef/z8F/CKav8Bf9YT1CNQsuceyPEo3eG4x9opCvUl/pGLDEj6bLNvS350
# DATA ddpQ9pKjIptIBqIHz3N7fDrI1bush/eczVZ+2OmwfIIuZ3jWNlaUssY2mXaFlGNCdxKF9/R9ZB8DreXWjJoLogX0vuGMKCI/eCom
# DATA fgRUS+yWu+B4Nf8ANcgGaY9Fqie2dHgCFFASJRS72euXykwW5WI9FWcx+vqoO0YkmuAz6Kbsf8WU6uP1AiUiU6BVvM62zQfK0IS+
# DATA BMIFaGjuSLTK3zxqWxq9M5+i1m/ftNX6m5vbGzd272x/3+1yoGY747C/5taLyuBSl9LER+oGdXiwuPNqRMA5TUo5WLtxj/YgvZQN
# DATA znfLYqDSZnG0TgkiG5qgVgsM3qU36sZ4tu/8qu6fL1WuLk+s9+U37tXKl+XB/vlK5eoq6kH2py228D+ffQHb/3ewyX+MDOIz2PFf
# DATA Agv4Knn2KXGCZ38ElvA1vPwaCiI3eFSBZ/DkQ3j2KHn2FEt8DH8/1WZsYoVsKOwiHEpJTQIcVNojsonHh9q9aDKzplJUOs92KQ3v
# DATA pegxmtcXF5H3yLzqBnCrL7YGnUX4Vrofn+elK0vBNPwfzz5D1gdc7hEyP2CIPDwYKcwJsUwY/1N8hwzxZzQZX+J8wc9nXz37Clji
# DATA E23rBjWV7MCOtbSSOvbs5eTbDbFBU/Ey/l6ZtT7Ym6e4Ok/xw/j9x9jNR/N237B4Pgue//L5j5Gt68UTG4FlwSbrC1uwqaO2fW9E
# DATA GD30b6Ccwzj5hRCBc+Oj19DbPU6Te9fq+3ZzarbOWIG3bbWxpXzhhfy9pdorrB9/S+79YHH/crkEm3HR7L1a8x+q8PRSefGNVIy9
# DATA gXmcG0Q3vh6COh2TMRlm9zytoWJfq6UT9gA2r6jK3sq+oiSYtfKMofvjrTtbm4mHIj+qhnYSqoeb+fmvnn1ZMRxA7Xba+Y+g8CNs
# DATA CIoBZ3j2GHmA8AdoXM31H55/AhT2NZInUi78/qU1qwxkGNvJPNblfdzJatz2FGLNTk8IdfokzNgLNCF/gK0FS57QoD4XYQd6/PwT
# DATA kHLsHoshSi4aENnQ5nb8NsbmeFgX43QX2vp6WacPV4aCXJdNgDM4MZXGX3SfBUVwMxJhygpgLc1gkZaBLPE5XX9AMfq30Qg59JF6
# DATA KYXz8FD6DQ/j+ceRVfvq+ccwJ0TGeCx9RrT1Ce/b+PlFp9N15x2QMUzYE55IbDog2eefJFwCH2pKkOWmbsdWG7TU0qj/ftZz17f4
# DATA AhvYxb3a9N/AFewmfZGee/4xcnYY2frWZtVsxjkIQkZUSte3tppbd7Z3G6tLy0v3etsb79xef2/93Y3m1vrtjVvNu9u3GpLGhqTj
# DATA B637WX0VcR96qbMLU1MTOtPcvfP2xm26rKBBsCi+eXt3Y/v2+q3m376329zZuLG9sUtFRP+tUdHmSfawtIrSu9v+vd7u9t2d3ebW
# DATA 9p3vfb+xfK/3zvr23725frt5a+O76ze+37y1efvt5sbt9TdvbdxsENYsXdTwaqHm6kthsRUiW71YkFG/EWhbJaDR4Y0mQ5Eq4NfV
# DATA K1dWrwRL9O/MOw2zYdJ8/nOmMKBgaAtfcn13UcwHVO/ZIZjMefOMQiTCPU1MKCyuTJEGgaLwQIQuo5DwBRDOV9DvJ8hzvnz+SxEG
# DATA 5c0jZWuJCH7SX+uKr2Ru6OuuqHE+CS/LdeFpLgK0Gnv7jnyOV9/xa2+6wj7U8HTTLrJN9/ag1j6B2VG9Qpav3FqbctlWsu7WBlk2
# DATA zEHHuZ8Nhx3Q6dPU2EIYRZJMH+rmto+exZ1DDiwg/ArtM6t4aHKQoQMxW0FISEFzcMOfNXR6DWfuNn/nHbxF0wIpN4AnMtRJXY1H
# DATA +k3WNf3jpbBscHJ9TkwWziWgHOA5T5jkf/Xs18RZ8RHyWmTFn6EpArYCCCDYaFWVfv4Lh1U7xzEtAveBnsr85eE8yIh3shFeoeeR
# DATA yciZloQSZTOpBsNzOSGh8SuSa36PnUPpwTtUvpIB4T/wW/wAUMzEfQQbHuQLOOCwEjSHpxVO2BOzJPF5F7eO4r7NM/NyFHwBffkF
# DATA nxvSiWBYfAL7CyCiuOpEGSlnOVDUemjx6iDqri4IfCxQ4jVRN7RFsRTnG3vpzfXd9TfXdzbwNEr3yzVV176UKb2dnZHNrpIE1kfv
# DATA e/p2VVZcvYoetLBWSKZ/oJVD1k3M8AkLICij4UMjS/OCgmQJrPPzxOm4ka2kH+pPrS5rxYO0SItBIi/B9See4mxTfKL9rmhFvF1A
# DATA j6UJfoKBOJm9G7bZnQTKdXKaELTOeV4NfOdkLqXVZTPetGXF37oNw7O2L46FDUogTdPNPo6qZJWff8+Wax1G8gwuWGl6C3dM4ZDo
# DATA 8rDbIfgfmH36Uy0NB2DhE+qw6j33bJ0rqYOp7JkxqRqbMSexj+HlJpriSv60kU9XWq51WcVG/U/1xz205B6C+80OF1b/KE2Aasoa
# DATA DjynwaSbW+vcACqi3+32D1rdza37V9VDr9cwOE3DUF3NmEj3+rHqUjjxQuEIVS4BvWJkxKQE5TJNhyIv27BMCgwWqY17IHSXLqmG
# DATA +G4AfbzwSJP9QwZjKm7zLmmJDAnFxiCzi+OHFTHJj9gwBnrCF2Q0fxo9HugFnwLXlRz1mFjsJ6Te2RwiYfvEE8uqZh0IzrZXMxI7
# DATA JGQGXvyExg7CVPwK5dei06GAu1nngOqWzWml2y/MaN3OQjkuoKftCeqC1sFVS579mk/ex9T1n9GL38tYP5dV/T2tBOkvN1DD0OO6
# DATA vbH73p3ttz15KTbFKl1HX8Yrv3NyrixJ8TL6zrLgeMgidNM+8TzBXoTinI6r4EtGZgkvTDAiqxzUYAG9sBL5x9YXAq+h84nDvbVV
# DATA MCJqh16tVJpZX8gHZO3/OSE9nNXTJ/oi13b9dEw2WosiSepD0nmfJm9vfL/x7vqtuxvKTgIPPE8d0gR0/mtbKWB7JcbQU35dVAyi
# DATA zkbQwpRhRHv+FV2yfUbC1tdslfiIFHVLuRLbLFtzUPH6fTqHUkKurmo0zO4ctzFXXzE9nTrBnpoKf/7vovaRtZSn1loveuoNAGr/
# DATA RCveyqMeemZfnKqYCnOhujDVL9rx3hbl23VttzRZFHJxGj8nFvdTZSMK+BjzYxzT1zx0GNQvI1qt2bZ4U9bMT1orV67ao2l3jjGa
# DATA saE8BGpSpGy8bK17YboJS4cH8XtA3GSHJ+Pe+7jJSIzutk4P2q26utGjXAxW3EG5khykvj2de1TjGOUSteeMS96fZA/5L31Xw5Go
# DATA TRwIHKnGc1eU935/FHr1yq1Zl5OVMMsbsNxKNlt0asaR4H0wndEDvLLGCvATT7CBuUnceWsdZm7n7js7huuilXHg3HLPESHCFjRu
# DATA uWw6Q92cywBCRGMuyen2hAj9Me9RJijYCPqw5qtYHO6iPQ6MhmAfYod8ypfTJEkvcw8vk8O/10u1JvcJjaDJS2PmvcKnSA8vu1OO
# DATA jpu9TOQgrgQprV8M+w9IFAz6bnsxlNlsQo7QttRdeFUC69CqHpHvazlJSt7qlNF9r/+g+KJEXQOQGI/djko0hSunmNTXlgxDx4WY
# DATA jZ//BE+Qj4FrfWmxW0rK2KAZXIzdQ9AtcIwU1Qsha3gaMAskcHXPER3Lv/i9FAmNe4mG/mlUWGResUZH00gCthqb4goCegXnvfEW
# DATA r3Ecdg3dLsRLeJT5D5Wrd66fiGzjFNTSiiZZMjsx1dpSB/eDupgqAxi5fKhL1q7TCDkfoEnL39F3e+/3MFpfw75KjdQLLpJxf7vh
# DATA k5hFXmRqV4vhrgA+UivAZ7lvNKFJUycd769wHsvx6aGRSYw+ViHd0BpK8fBvE9wJvpIO8Dyk7nKr8yFVyeGrmDtiWOoww+wQ90a0
# DATA BoqnoYb21PISwly6Xy7Hm7SG61FI2ehr0Zp0FChDAfZgzw4ZkWlDOjvqQM+G5MIrTe9z9Cd+ldi+ctcwwXPSJRmDdMtZCV2niCqn
# DATA 1LVYYq9zxCKBNRHz1PRnA20ce5JFJOWLOEpLQ0oIf2SPk47w6Lk8jSFrp/sOd1UVmI6QOMgUtN3n/IG+DOEOm+J4iQSqQ6ng0e58
# DATA G+r/lgNVWPI/Auf6LQjFoCo//yfDxdhUCcycdGWQzkAdRdE04OPEAzWHZNHZVbEGzinoXoEIt6eD0g0is1l66yDvdzGfmjVBUlO3
# DATA u4gPFuY6JEAi73fvU6agvDnMuq1R537WHPXtOCkUBJyydKUahlo5In1VSytT5Pmfi0BsHABZiH+MN6w0s2TIwNt7Usaf/RbPHdZa
# DATA HtF8P7auEdVg1aYhZhUeh7M7TEfXL6Ft0NZJx/8I2Wlxh10x3Z2rBaGAXjYeDVsIJMGUoCwSINdqLBlEEcL5N3cziCZ43MMQX86j
# DATA 1G2dZcM8wUyuSetohDjm/R4lkCU/0esC1sJB6Iy2oj+kb2piDjaGv6kTU9WrnbVOu/ZRal7wcw4LqRbWK3wPr/dDIjbIOouJtqv7
# DATA G6FwiSO+p1H7qnzN3ZfWQhg10KIssiXSCs1oPfAQlNWnUBDoqBe+Dfzpmhu/TeMy+ihuuPNUoSel9eR8Yiwh6s7hzs60Kwe3F+Sd
# DATA 6s+svC6UbB+RRPuUdidKtdrNXdn8SNrAbfITcRT5Es0Mj/Ulj1xQPC7gt3zTxur7Z2RzY7Ml8eInjiHC9YQxixW7FxXQIrXzAj1S
# DATA pLK4imIdnlxu2sm54GgOcr7FjnDqZPKtRFBtGZdJgIY6vSo5u+rpFWwv0OfvM4hSv9vWqE1ETgv+mTrLCTuqpKBQT2aHf0SD8vMf
# DATA qw5UA92So++VPKG+Ki7UZv/KjFIhNXkRcXMv1XOO92mGc8qo+GtOKZQ1UTY0H3O9IgzqgJZHyD9idXX+2XCOneK5UKYGi5cqmcjr
# DATA gfm09qIvZD8sOeFjW2wyRkLHuBZKWvU5ohMVGWtxm/xNCMbCEfOKjaUzHDUKp0x7KSskar233C/7g1Dlo9KM/TKu9qoSpKnwl/iN
# DATA P18XUYLDQc6h+bprqXtO1g3KvwRnA+F4ZyUVpGEFcnYN1oBcIWnzsVo7NP2jOmTfNp3TCXYkwlwlaSKYgjLvTGhSsFiBTerXMOJP
# DATA 6eqDL40eKTfVJBSfHofWKJUQ1CVevbnnUAIo6pNvaRW5YAB/oSZg7w5TN0o67us48ZgyNFNqa4ddjhpTtszwLTVYdZiDJVWsD1XJ
# DATA GGibYbTHp7ZNyJ5JYq1W19zLeFVwFuucv8fi84MAhy2YuRMQNU07dieHndMW+VAXC1hW96S4pyGqRuQmcTr9vsCsI7Zhq5eMxTij
# DATA jltiuq6XgGLodp85d4+/3G58FG9GfmYPrjhiCsnOjVySf4zu9ZIjI8dtz/es6CFrh2gAgFXyv3M/xLZp831lBb995+ZGc2d3fXdD
# DATA x8NsbuzQjhUmSvBAeMJKZ8y4yMhexFxnLA/nbXJTAafGShxwPnUdSvTg3E/rOyr/+tKKE5NwmdNOjmDVblQYm/ry+AWj1NcKicc3
# DATA JFYJJ9K7j5FeKVAYHY1n34OEU8dm/ejgGzQDf50s9V999VWjEetZtgPEtzNGkRDk4Ox+pz/Ok8131r+7UUnGOSdGQH/AB5mVLro3
# DATA EtsfbJYBomFaLTLSXfKjcX/USn4IJIEHOy3kA4oLH2YwteOMos87hFqE2bvaosVSWMZ4YMLNJRiRWUDF23nkTrjv7lGln7klbeug
# DATA O5mkSc+vAaqDlGrBYkrPihaIylUCnU370HZbvSYDS6JduSnSfImHVuFZxpj/w5MOpYG3XDkFc0QYQruBJK0MB/LDMlE2uUl6YZsV
# DATA WHswuSaUB5UOeYVtiFRgsZoHHcRpozV90Bq2jT0B736LTcJsVqdgExnOtHKB4PHP5IJhG3z+wLejHCn2SF3yJiSlPQHl82P2jPGs
# DATA ROQnYszjvyjwKfRufGWyFRKWAyEXQ4oDPszJnpEJ5x8gLNYH916JQMPZ3vOOcwmbFrFfT599zrfYaIQCiZoukj6OTIUoLKh4UwRJ
# DATA bGj3OTCZ8r3rpZKHhaOX9+74Y17ql0tv1O/V+M/y+XKFg/249jyDVu6f7Iz0EV1fxIfK10zh+BRtNc1AXXILxhrUEH9D94gIJ8Wv
# DATA 94Kz4zdTnvdCka957JlynX4j0rdgl5DTGl/gi8dMAjwXpN0SejSAHj8oESiY45ZegyMJ46D2lvaTS8laea++5olp2HAwK7gn+M3U
# DATA 8f1GvCJQzX5EJCzLLfFGemRoN/qMrUkycPT9mHYDeZ3t9sgpfqc5BpDUT3gzOV7In4lh/ykHpLPFV1GWwYLO3e1jv5HCcAQ2vQou
# DATA GUbqqCw7flF5vm7XqARfMLdJPp1ahSyfFco9YPdQOJnTpmATwTvXtbN35n9FnCWn7AATFOzeuSP8nvGH0K6aTje879PFH0yNU0hr
# DATA rn5Vf+P6M2cm5QKDtPsaLIXflI+OyQtqLcb835K62u0Ip0E90zNgFQqHZPkhB1Qa+9IF/FIc7waO1f4nsiF+xLGZHn8KLnCe6HhC
# DATA n3NxbgXsLyXocLYfPtlh8Qqhit3N47zku2+RxNhpDWQiLqgFNPLuNpbUTk/Nlr9b7He6UXiue1kwy8F8/hvMD0+B9n79AwUWfhpE
# DATA cnxNLOlj+u+Pnz0WGeeiczkYkFfFHic7Ed/0RsP0nBz3gjtvoQgnkh3pjxs05Ce/NWFbFFdIbVInmJv/AUP6lIIrHz3/xfP/Lsxb
# DATA zY8KaYha3f7IcS3QgEgN6Dr9Y6LYj6GlJ6EY9YWOeRGAl0ZB1Ji42G9tScCgBS4rgsLqirI/c1Nkdl5beu2qmpXDE6Yb+g771/G9
# DATA 2z1CVrtHXisEp7ofzso/OyMuIIqoNfspnXzkjEgPrDEU2e3FxWKKcV7bvguVKPGOdOLqoq4b+1FYAjZGkuV+xeZ84pI2w2b5r1aU
# DATA ri9iq3n5Sujsw8COGbAuZcrUti2VGUDGzs+d4VPHKoF2lGcb6OS7RWiS5bK+/Sf5DEUxdJquIejR+9lZXtq7JO3IJ/btKrXs4QhN
# DATA wfPdLytfPtv87t1eaEUaW68H7mZzX67PcXCEpuN4oJ3uqbJ7n/PVCLmh8u0feoSxMb8e8XULOq89lBXLx1TvNBHO/XNaAz6QmrlR
# DATA qZo47MZXspFC+a9y7GzRrkauf63ZF1yaqyqUUsagdmdV+SuznE7F2Wg5xQOfR2zc7ucCf77IzQ8tqAbbLbzjJayW6CJPcYHRnaVV
# DATA sm99bQcX4xnDg3VW0lhzbE+tOOW7u48/Wv5md4LZASBDYVCL8QEvmi/H4+yb2hfAP8QVE7Hnau0sG+AfYqiyPAWNQIUne1pRXF6i
# DATA xdE6/FIjeFjkilPgH/BL5ST/FV2r4eFOyBQJxkrBnP0WnXEoXNSEiD//WB3tNkaCJQxGnGDiUpva/A01K3tmg+/T2A1oRXxrSfEg
# DATA KMYNQLFFlS/1tUTRae+I20W0kh0dZWQghM6XlOVwFruaZ0S64WljKrb34I/fq/GQnKd9WAtX3+gWj4qGS6DVuLa6ezxAfu7EWYch
# DATA SFwoiEFy2sWxliLR+y5Dl+IeIoAznVyEe9fpm1ubmqwFXmpmHEqb2gRcxVSEaTzYtNEgFaWQeV9A7SATyZcckYLEZqKdJFJNQm5i
# DATA oB4WjHC47xTDcukr6ks1zID+OyiAIvF6KyrZM1REqSzG39Bi7C3t14YarYieVJc1flFdlbGXw/oWoSHBr9HxkIHE1d8/Ejj0doce
# DATA w5piMgDEBAcZ5SE5yrXabXoCAll21Hk/jd5OPvv3wp2Lm/1nQP0omP6UYrVgfb7gKFBloUp4Bz3FjUJbhALQsByBaX1IHpS/sHWm
# DATA j62FkXXYkwnESC76yy9QG/QHpfRg3OliIg26RLDufHZPOrmwEMQJwSuEPsHVoYsTJQfQLh74ejjod/mKG09MJStY7Q0xH2rWQ/pg
# DATA YGK5g8K8Aj3oEUJwdjF4BxrsUeIDHT+GcMVwINbCEdoQ/zjO80uXYgGPvvRlElDgGWqpS3VR3jQoYYr2/fSVV1RssiZR+5SJcV37
# DATA /NDWDuyUdS1ldzFsmDT5/VifJRUIlGWYK7sdcTLlam7cLBnG+aSwzOEsFqjexeotuAH1lpwcdjoMlVecq/DojTKG4omaspbhGeEU
# DATA /k92Qui1K5xzfeU4JO6oSm7e3tldv31jo7n7/a0NXFbkZrBDiJExTm+fwfYPT7L2uJsN04lvNeT/lQ76/e4M0hMuzJKwM5+KPzca
# DATA SVETmgeVCzpgzTzMh9hG8Uvwy9qEvAv5W4rwy85hK/OEdoQ/47GrhRwTW/uIL/A+J5y6JyCWPpXwYMd7avrhy7C2tC0uJ+n18G4k
# DATA tLo6waN8TaadaR8XX6Nq/3V9G+y6aIX8oG5lviGZMsJdPBru6iPbIWJjP7PkS6zhWMvwwdymstmC59cxwfNJHJOGrpm/kBj9GcL1
# DATA FNY9i/3PYOSsih12W6yLOV+cyhpgRnU9m6FTnlh5EdtDLxEQTlxsmT5Hjx2NRYEZWlEU4d28udr9La5NBLjiuiLwL0UrpsvBr5TU
# DATA gzd/DMx3QYr3qP7cncZ6QvwmdvhP3EAKVzkmLdfGMtXxU8joGsqBI7zea7A1vJLYttHGHinzbPor7+uXxoTYsAtYmacicrflg0zw
# DATA doiuHlw82jV3sdhdKCWyQWHBLWb0jHRi7J0FbflbvqDGlpbuPb3T9H7m9TtF/V6bVPXfa5Pqmv6xCi+uvdY62HeeqL+X2U9OfyzO
# DATA ZhjVYyrMZxgY8Si52PnwhNj/I3aM+CnioShXAIOn/kkQIbFXsAAoCJth2aET59pTop4sY/SONv/Xfb9RkiXYc1MsTkKDbqYXHdCJ
# DATA TlD6b6jMljUyTBlTFmeIQgevurKzqGhfeMKjwm7JrsVS8mfFPat3jOdVdCtMlC/WTCs+WcIVlK6GRKGfQVBH4U2IBcRLimbMF992
# DATA 22T0x2uTXf7j6uTvxEH/noptpm6hkusBgOtkPKE9OxLOqsKy/IBpP+orHuxV8BTrcvxr8HkT0xrAKpuOe5BI7pHugB19jSeKtmeQ
# DATA I1jsIqcO5wHozp/S8aCOD9pXYn81mNTVqh3gE0IJFa6w6T76yti5lfKIQdqd+CCAMDc4H/clzUjMYRAdCQ1J4i/P24mASSiCU7/L
# DATA fci1OT3xCiNl/ojOO3jLVnjkxq3Y4ZUjdnJWOFDJKslD2S+qEvhKu5cNekYOA4BKMWJ7X3GN2YUvIwCs80zQ1xxAQ05dIix9YVu2
# DATA p1xb207qe5e4Y4brgsxwyQxWuC7dK4Xhl5bfehB9pLOvFl8kmPiJEAMId4Q0MSMAx8UGUv4M3s0IezqIi6Rc8/PdP06qOoN/K3kD
# DATA HvM5PGUBxF/sMRY3TMIJQiSIeh3QfdoZFW1Juf5ouiBD03fxi26JeWItqA0vykJdOEcC1wICqs8dNxsnHb6pDqI1wyAP7pR1008P
# DATA zE0//5yfNc263n+suRdDzRVSh4OqY9zSaaJch/TZd+iF/uN2Bp7QddyUMMTlsSgdba5iXpnYHPmHxD6hUhvTm9zCOfK0r2yvp60e
# DATA SODtBM0eVt44cdrnj6DrIiYzx3+VG7ntGh6T3Of0GLwQMrmiGvkFAgQmb7+IE5slaPOji2CY/wV3rljcFWCZCN3uXaw5oBR1Fty1
# DATA WkyUXc8fk5ctY6ixp/EUljl91nhXaf0EGwid8SzBJCa9Bzm4bZc7383MO5IdZ9t9R/BVrVzAOx2BksnBXnAhUInzLXiz6STWidgd
# DATA My+bYyPCavvf0AVHBDAf+A7tpUmM8ykHAIUJn2HzWRMDuZrMnlQgV0mCXZBZXSj03kUa438cmLGegQ/Hb+gNob7n4qfIZvCj9ljm
# DATA 5t5wAL40Y2JMiyCSwi3PZWZJsKqUkbv3DXiSktXnD9oMoul0CB3NSiRm0weg8hGCzNBnoQRZoAPfZIeDINM5WGeASAQalSuZuHw0
# DATA GHRkuFO3p1pW2/V4v0i4CglxvtDR/1XDRotphsNGxbjdInroZnhT3H/Qw5SNvdYgP+mPwstvG/M5vd/vjk/VcWPcqUZnAzQxpQed
# DATA Xpuuy7jTdTvfIF708zrVE3doIrS9UOg681tTFSXCF7LFJa6nbd1lP9oBl8oRTdY9ErUtcvzHxGUb0TB4T030g9R5ePMwGrOTyxaX
# DATA 1miif6ql3O9IDFeQf5WtI0thkvIvdQw2x5wFVAVBKV/KYdbNWnkmOavrCzMdLz1w2deTtaXA0qh16x4Q7rBzqB1CYQ/372ecRxII
# DATA mw330gXfDXR65pnXJiZyjX7q6DX5Zrm4VyrejCPMdGyZVHSiy1zbF1a7nJSWKuXkUlJaS6qi+MHzcjDRdJdSsoMrZ8Zw+mGbwRBS
# DATA 8XSpmMFoxxTlJxN4Gi24rkoOtvOodUyIpNJGbWiBO9dTT7hVGMro0cTJrKB6PQRSlsaCrhpqmL2OC4WIqWmJbp+lrcvQVhmaqJbu
# DATA B4/Lb9CLN+qt0/bVtQ9aw9Ora/CQzoljD5TJzI5CHtUg+cZeVLGwVoOX/vqPBwxEXDKNu9lwzXM79V8pPT45HNY6fZNHapG9uvSv
# DATA kNbk2GgKgLrx5tTilP60GSihVDR8go35SBhIXFoM3e3QhW3B85k5Nx5n2geN/qgOhv2HZ97PKiv1Q9tBzXJvC13djIcbO71NAmo0
# DATA aGJze9WggwVFo87niBF3wLE82x1MGWo76rpBF98uYus0/45gfAwVgjfFRlISc7mymysy0lIUvqJ/3Wsxu1ikD7GOVaK9jZb0PoXn
# DATA FEg0Ti+dvk3sTWOr1DxizNCBf7AOypldZBJlm7RydNDzT8DchzRgScnETstvOZ4soIO8USo7SaebFhxteNK67dqZOpomn3dxPf19
# DATA dVQb9A8tcVsdECQRI/ZaHwlQRi4Syj3dAV4bEXRP9DwbQ67uSeSdPYVxyAY5EobvCziG8et/WDX0KrPkZ6yytig3EXiFO6jCuBe5
# DATA XHgPZVOY7wfoj12J63Zb+gLMUp2CiYlV1KVSLZgYbj7o9Hp4Hx0lKWHtZlodxi4H/BwnV8EgJc5rL4bfoHq2P89o9Zv54mLtNfZj
# DATA 4aFgYTw8VlNgx/abQmjlUnFsr+0eop6W1REowwB1hTHDg4adXndmn+i5CX3gsdtH/CS04tGX6xGH9bkIpvCr5QgVXZySpm8Z7p8f
# DATA ZTUn5RyxLxvzaydjomXRbKMneDeSEU+yAvqutsaDlity4Vtxv1yRlmwpAsZaY3eEmrLj5E4ceNzrSN3eln330Eh7pmwkpClRlKEi
# DATA xD3qiCcw85bUJ8xzoYK6OyubTBpwlouEVZeuT0KhdI74irnINdYBZ2IvRJdeX6j3XdrG9hr0h8eUqMTQV421MBfUZTqp67Y7EUVd
# DATA vSyHbu/+FrnQ9uCQz4pBKzsBAupVxE1eKeXI/JyJKYXDqARSSChMpQ46CmfEERCUJ+RS+QjkPjZCuAJiKRxUJZBsQmHN/Z7rnUAx
# DATA +1/QF0mWKop65Rny6EJ7GsyyqMi/AU6XasH3eVXPX5exhEFSw1YHVuQuf/Zd/iphKYvrq4snY/toq2z2mLXtv7OjcT3u6vqI6vEU
# DATA QMWKOCfR5ZJ6y5TiuRsoCGP7Alh7Gfl3LBqBSU9XxVzUxExSU29jYpcji3/2qxFcLFNX24KRqdpNqi6akiB0njh41xeD9y3ElG+p
# DATA sMm41TSKWiAe8Axb8A2gEqSeA8eF0Be4cwGWR9TPQuMFdbslz70n8HKYCauP7jlBDOvzX2Akm0ombzBm+Y2FwmQufITYitAUPMeS
# DATA +oUwSe2rdEru8k36aRIKI8I0MKi3ipTjpHZ8XTDO4bw6OEuy1rDbIRlLeHHOZ3TWalvN9QntcQA6fGskCI4daLxzmkGtU5SO85NW
# DATA u//AxZuthTALrt/o4n+k1+jiDJ9R3ef/lC6jc9CcHoA4jZpF8HxGF2Meoy4sqQ1NIi6k7m6oqQBht616BHbXhTeIuWnVA+gGo1bY
# DATA G0l8kvs90MG6foaHGGk41gJV0e2Paa+4R7z8YfsJM2BC8caD2oNUYqcVK9eBikvRTBnjUSQg93faT9AKqv7aydX2S352MarQ43th
# DATA pBdh6JGLbldgiCSGsnwXpwA8qAPRdYoNnuIZEiIJ2UXtx6awaSDW6l8SOEKOdzwEFQMsBhBzLQM8FNcNKYrqxKTztYWJUwyfMgUI
# DATA wo0AfOIOwJf96lF4CEe8i3pCEIeeWsLDE7EUdqPBhZ+KJXrzPxYt432uZHZakVHagq3glmKysumrn/g5htGkPaMu0c5TGE0vlD9k
# DATA Su4Qz6NcOfFNYWnXCfyL88bB+fc5PP29ip/7mmUwD0iTHhmkXCfph+8x3GtnDytaEszoarClEapnwubEsuG8nly7hDlw6D9THMMN
# DATA bBS5fD99/jOVA/ZTHis8cNPXkgsOXt5EUHJU7oy628tKotJR1JMwZYZkqMNJwJKnfKOy1L+6tDQpHLiH2gF9UiZRQvH2psQG9a4k
# DATA 7E3RCBzwyxE/4mhOjYpKT1WcasKOeKEl1/YNaMl2mlBkOts15UhcT6TByTRXClsSbapzyQDS8blkZQIl/HQQdxtOqoyZPE85cMWu
# DATA NciL0roJqBumYF1S1GOOfHhfquPn5C8mBSdarMCb0sjyG5olg3aG0nyeIK9JML3XmdJKGY28NURjI+VMZTR3atRqC2e/lmxQAjEU
# DATA FqBaTqDv5AnWbQuk9QABO+gjIlGQR/eoFodZD+WtWd7t9l6Iy6GCoP1n0bh8bcuXVRXifzkoEUL9z++fr2WpP5t/Utzr3woxlvRf
# DATA G/QPUJuTNt1JfGXvsHiz7r6zGAEaxZQe3ht5IEKW2GLDFJBFg2EM3GGxSavdyUn7LVnY9pZtUzMUwbRX0i4Ss41mr+8L4tcLVkxX
# DATA 5A5B5MnZVwja5O+5gV7o5kHzJP6oGFekTHDE/0uYIZwgTj0vdAkVk/knj3wHUtsLg4JT8ccmsX2RvPwLbXWhrjZxL5Xkh5wA/eH7
# DATA DFrtGgvnvz6pSRNo4TMITlGLoJR0zIG6A9KDdDEt8OW3st4nNHMMq/S0MMlXocRUrZpjrgABFR/s62tueSBy6ZzzwodBk89MH9qq
# DATA 4n8Yt1ZJTcZiMrCm0M80TtzXMVnyYwuImgNXyr6hb3qycmeKCZrXAZt9klgmwNlTHDGlMK5GHJJ3vlzOMt4CuAy1FfVrGx03blNS
# DATA hqBwsHbTmHLCtHU9kM9taGNUOj+k/fxzK3BGEkB41lCyTTo95i803974fmQb/M/4h5+wqRlz2/InQY2023EsA+cEFXTaElgAWwyy
# DATA uHYgBwplsn8y89C6YiseTIDnpiyYt44rQD3RTndGGWS3ZP57L91sgxDmNuzo33XYMtzGPkn9o2HLQgrY259MyX5dd8941Ow7W/0h
# DATA h90M4A8DwETu71t3tgkiegX+l7p+rtSAnITQhV4O++xUO0vFj0RxZHVcpCouuAEjjKSp9kSMApTY4uafdH4KKPuFTkHL30TQUYr9
# DATA TTwk9jBeai5Iw0LwdGFGqad0sDisfRhjUFcxbxhRi9H7EH+elw7nm8ny7Imru8yvHAf5In8M1w9jUgzMNhWOrRRjpwzvFZAbPg7E
# DATA 5dIUB9DyiwJvebw4AmIY9i5WYxqqYeCu9KJIlVEctG8Ip/I/yv/3RWFHdaYWV8ANc26zPfYL9DDQ14S/evbrSiIYa1GzpwPv9A1A
# DATA B4rvMm1012mrCH/PqFx97VlZsL9K1PqceH2WC7h2Xa865c1jq6alq0J9ze8K+0QQgC57nI7155ZdKCAVJcYzJp/pSv0FNuNMQNML
# DATA bP/44c8w31Mp3fitTJFVHUPEsD8CQYj9FmGT1VUTe/CDA5bhD75ytSQzUjDkhVSYFLe9ZwkjxCNRGUdhRaoWCyzlmP0mxLOObJYo
# DATA OObMyOU9uvuuWeExjRRZHzrJNNCOYMZUUHI/+kEbsSnSOpqz9EKQqsZ38Ee0o0fMZOOd3r/AANX9HS6cGhC7Zcg6V4yXhu6POp3V
# DATA ioskBA3HDFd0fSs1Lzj355cuwaNKcumSbmESplSvONvRQdCC2iXo66BLfv4ncISwyIF/NZHeXFE1N1KqKot3w33cWSX1RN1+5vkD
# DATA TjjO6Ht5jbHLTrKHpdWV8oJOikByVwyvz6sBJL51Z2f3u9sbO82t9Z2d9+5s3yTLP3/Ii56wCt/d2dimIArrtNQvb77pvvJb8cAF
# DATA j6xztr64qH7Uz1U3Jn9juHf7oH5lbXVlsbj172zfub3b3Lh9s3nzzjvrmxi+n56MRoMc2kZSMyuSbq3f3rhliuk3fpM7d99sbt19
# DATA 89bmDVPYkbDGw25eclbVrDxurb1rddSy3npv8yb0bP3NWxvQu43vrN+9hUsD4sc4Cwfyzsbu9uYNM9et9mmHnEzUC1yx6MqurJWD
# DATA 1t7bePOtO3feFoJovrWxfpOajdKFWOpho2LkohCzFqHdLcoEF0rPg9ZolA17FID3A5z4YVYjeOoMd36ZouYatUuvpK5Ap/JGSvUK
# DATA 9QJvI2vveGxUuodVxgemvCT2a9aTgMGoxo66reO8QU1OSWxL7V9uEMAqtBCyq8v0ymYOWEWYASFAIC/gCaaIz4NMeebxD6Utyys3
# DATA AJISIyn4Vz9XEv5+Ob03vNdD3NeXL+TvR4Cl2uBxHd17JE2UGEXNCSvZpWxIdgRqxz/4jlFEOudOZ9A6wxttGBxeQ9Twb7zVyrOr
# DATA a7WDq2tyy6amReFBcaSR40EdyQonbdNJ+37Zhc+Rd3vvi8AgHlqtG9lwtJWd4s754YPR1vgA+PbbAlUPPbFe4094g798JF12h30X
# DATA 1529YJ1Lh5J5UUl2zwb8Z7Aq9sR+hiY/cYAk8GKVe/ERZRZgk6BBlnuEUDIIGfsReRr/+NlTMlaz3ZYgnJ7GE54KZR69rAWbxjnT
# DATA 2+Rez3SokZ4LoivQ9MtAwzsbt76zs7uxfqv51u7u1g7VhCV9bW1tdYGaWr/xDrS3vvsWPE0X77eGi93OwaLWZBdbh6dZ9UF2MOz3
# DATA R+nC7e9u3v5e8/Y61HlrfYfq0IXkkGzqOV1+Ng/GoPbL7feV5ZXrQN2wv6z9ROob3uOA7tYuuRGuCKKGi1jNDuGfYZqmC0BDe0l1
# DATA J4n0bjjuLVJrtbx/+H6yfx3vDBn+BB8AR2y88koJzvdkEfWIxV42Whz3Og/1Jn2Jr4COkvS/5cggXn7lFan4cvJBAkfTIKlu/Ahm
# DATA hr6yV9vHt6+8klofos6fJtXq7A6KrXsB/n/2MDtMFsWdi8Qy8pGs5ScJlU+qxwgLmp32QbE4OrqeLsBU7NuziCvTpLTiJR+IRlvl
# DATA hiXP+Rl91JwlRQ4OWjn81yMHfDzspwYSBxEyGBFH6gafleehy3XwVTX98jtA/yipF0FWIqsGXZ7Eeean5ACCHh+PUE+P+Ujjfqgu
# DATA LWsOqiDRpP3T97F5cmFY6r965Uoloa64qdRPs1ELoe9gxKoeuzqo8cF+gANtWOqj6Re4XcbQw6QZq8roFoG4xS+BokkKOBbiabCL
# DATA aM+JpZWVeQctBgW8XXvkjR8ezJiBwxP4ZIkGry45H7Q6IyYBEsVKKgq2c5r1x6PGypJ0DI9DO4bTyahN6BogZ7xDeEdsG4Njod3q
# DATA gopqGaWpEe2CiQesmKlVA2yrtiCivW9k3SP0Ke5SOfpQjBsWfDBW1L33xNJR4KVQAbA6fpOeaMweOLU6R6iAZFPyFBKiCJTMF9GX
# DATA 4PAEGqgN4HTTtn3TSrCTsKtLybedMp6H0rcbyfLq8tKrK3NvJdtVKTzHmLJ2qgY9TMf5UlYVtM1YvTG+L2LCz1pHIhCq3ONV/N+b
# DATA G3D4JDc2tnc3v7N5Y313g57WLr1B/4KmELxLK+qTJHnuOOuHnwkG/JtwOMFgxFJnXRKqa6yHA2X9wHMQDoKaODXlebe2tfFOE4fd
# DATA HPVBadimv0vYCVAsyuVau3Oc5WoKqNckFmNNOM/Rp0HAfZryEk41ch5AJm9NZ9lpoSaoYyQqJx9we+9ubG9+5/vN711Zeg1YPUwZ
# DATA EPmNt0AfcmqCltI5HZ9aGcix7u6tHYkiwj/vLzdXJECm1QaaQyJGZlCDU6s/QpffEp4vwh+Yu5zgDTIzCGSDQfFv68bcECuRtdGa
# DATA gJX36h7K6ijmoIPwGCIJqGmE8fXQF6nfK5XS5ZVXa0vw/5ZTLdkbdgYzUFpB/I6HpdpyRXer6ncZM4q3cpAtHxT42WAn1LQ+GLYG
# DATA Te5RCWrwHQbIT4ppNLTCiW2CMDceFhk/zBnj0BpXQT44yLIhkdlBp9caAhX0h6cioGt6w2NHEW7xZ9zMIAxM+yE6FTsQgeiUgSF0
# DATA P1U5nWy0XyCXKrMLyvnxUVou/JoaQp7hqdAtHaXf3dgFJog7cXG5towK01swTfXkXM3WBJ/d0EtbTw676GeFmhX8Hya+JHWlXJ42
# DATA kytLS8gMO2Q45y4AE75fAiFWXXKU95b3kUbXlpamzxYfJgxe5GiGWlMVnePOjigctvKxiT6YvvZhNLM8d9wx3ZOINgOSaN7NskGp
# DATA tmKCiNyCvKAue7PzyMtqfkgQ/39ILPDhrzgnMSo4GOC3e2OL/KJQbq/9EMRYAkgCxlThT5bLkvTlj5IQAJnsJyrtS8hx8Vrkd5z1
# DATA C8UVEnerfBekJBGlQuBdZMnYgvIOOn/BN8XN6hLuLxEDmqPDAVE/+ZuJvNHs9vsD9CTj0MFKgoJNE2+G8Ph14gln2fVG3bzZareH
# DATA WZ6zL0uKmkZ9ttYCfDWhu6wm2ir7h/2uicTTA4onrHENELqwo39HBsvStNSdJRZpUjmikFFcreQ8VmWi/LYDZxjrAkzFxP2URIkv
# DATA /dP1a+e2y5lSZXCGfiwR016qKxUYpxCI7yjdq8Ox4Dx1xMNgHlDVcKZYh9Y6ZGNtQrdLIiwemYOkXjA11BdNJ12C/UP1WTbMUcr5
# DATA h+jxuXxgch1VUjz85AE5xdodUOGpLBlcoGVdh4+fOT/Exm9tEVT0b1Lu1JAFgJacWuWPxy0ydh+BAqvu41/BN3j0GAZeTs7PleK6
# DATA trJ8PZlopwkojruS6/zDpeQH53ZHJvC9N0p1dpotv/FKrCE0I7CUzhub5kcrafaWd/wGQtIwggjsm2tLUxKokHYl8bBPtfnuUUKZ
# DATA UZ5gAkMni5BEzX4iEjZvC3XOWluiNR6d9Ied0Zk1/yTS6l6tra3ytc9RamZXb4rU0lj0XAxxbZgSYPIWLIJRO+3akk8xdinadgVF
# DATA RL4hw3ROpgzbRLG2tnZ9ARZoYcbXY59z2qd5MOMt/Pa5ockJNdnn25/kH5IfLN6rPci63SphQ7HlC5StbjfrHWeLLk73K6qnfIMO
# DATA jPnctZ9ID5zteTbIyLa8CLul07MKdPLWAYZAsOIGPbVejlBwI8fGV8bDTtJYW1rjl7I/9AAWLbpfXbqWqNuSc00yk1eG2Y/GGdob
# DATA hh3aFzjzZm8w5KFn4rtsCOVy4tLJech4aE6B1+mjLE9IT6ityL+rsjJQZJiRN+4JsFuQXd/P9LBnkAzsaY9kzv0OFNCEv/jYC1sF
# DATA j5zV0LKrdZv+WzWbeK1QUHsw7NyH127dGdODa7cycz6Q7BbH+XARpm+YsUixeDI67fJ7WPc+BfOYKhmKlE3Cvwc6ShbhPzWrQrvd
# DATA PAEtByb1e9UbrDlX0Q5evcPXYSCB5L3O0VHS6j5oneVBrW3EcRxmw+pWv9s5PEMDZOdwJAFG1QcnWa96OOznuTxxmtF0/IN/SBYf
# DATA 4gSgE/+ivc8Oux3EEAGFrHnQb5+x9WLJbJXj4eCwyeYEVuFgHyzl3ntUKqa9R+ma/oKtM02Aoy6SABffjjCKe/dqpTdeslgKHU3t
# DATA rHeG4ZfX4zvY2+/4n0Xe9bJhcb8uLPCl5+bWu1ebtzd237uz/TaeabqLzc7g/tVmhnereWoXvnHn9nc2v4sXy/TttA3USU6n6cGw
# DATA 02ZUvqxH7AiaWIMXIhhbTzH7OgnSdhPN/oCyX53brn+9bIQuMTVuu3YMWwVWnGyZqqG01xqlE2lKA/+cu/50WLYqo4Eqy1jBzXhF
# DATA 4xV9QPmd2pf7mLIK+9+uKH9dO+xiDs9SGYrl6GkDLqu37BdZAN2qCgU4ciw4bG7dv1rn5Goc5qDukp5ylmRKXS1JXCT/gPa2Zscz
# DATA zwUUehAhE3RAlY5YMbNo3OYICPVyL6y77wFW9QfKW1TVZ/OrTRGR5LOlWGkkPCFBztskP8gRzSlvk6dGODKglvb/ptS9auoiLUeK
# DATA PkTpstXlEbjvKP8zvYt90hvfbHdRm7x58MtprGGZ78DDduY2q/A247bxrz+hdT2FwIhzECcwFpm9L8dq6ejP6MyoaCFKme3MkspR
# DATA JQUuJ2kTbQohEXK2qtnFoqEOsseeUjIQnvGq7J+ns9VX255VENH+RIfoFmH2xdJj6PSGRekxcNd8Ez7Is5HcnK8KKRBl+f7L5JJG
# DATA LLbIaZYn327D04Y8TYjn2TIaIZJRQdiJ+Mk/IasU3sQ//4kAUBFE1SwXWlAlW+hR6mP9ar5eLsierSpGXQStVtkfknRIyw9SFXDY
# DATA o65lKZ2mJWhqUvyVVE6klL818UOGoj33TqOLnEhyyRgm0TVBfO7URUkkP8sPRyHQsjwOjpCI6yaXLPTTNB+gTOYUpR4mMlc5LaR0
# DATA 4EaLnixeQC/Qxz1i3/co0O1erXb5Xk3pc8J6yU+KbEqjocLARy65lMYsyKFrlnRH+WaVp20v3kGyEpIBSY8+9C6nPHF+4mHti64Q
# DATA geyMR8FW0v1VwoBF1qE7mTWbuAUw3DHg3HHDerBlQyHkfEKQQ6ofuQV7SMsub2KOyx1lU3EOQfUcFnEprKWO2aLaxw+a0xsI96Qq
# DATA j3hYIyJ73fi3k6VI5mC/D6Zi0DtoID6zF9jrvzf9KYzBU8dpTDbi6dkzE4u+unjBtlzRLU+pZs+oVdMfatiCIkh2RNfrNIUsDSON
# DATA zpk6FxwlQFUxOkDw/ZhMTRAealj1ZAldRayBwpPJguMUHRHqxZFafWfGsR56Seodi8EEEWFqIUK38Y9FKYolKUz2DGT1iC4A6PaI
# DATA jKMgRX3Ed00EGUgILuokj7GsMPfNnjmncTpVxxaKzpzY6oWDrnjaYKBFl63w1emKlnZfwiPEma54vVKBECLSHjFdK/gtFB9r7M/r
# DATA nBZ61NPWWNbW6bjpgKIzVozrXnpujkTxRCbH4T5U2TGxS7dzfDJSqkFFjqsmmrcaEgxPznvwnBz4sN4i9gADM9hFjgAfVOFsdCiO
# DATA dYv8VoCVZCqwA/3xaDAelVrD4zGGDNiB4IEfgQQgcTie/KgNxz1TGwHOBjDKrMntyi0jmnrVn+JSsHzFclX2L4Ct5ne5/MbDAWYM
# DATA nyGbmV2Ft7KfuBIzbzRUkXR30eHEhciTMdFK4T35N/g9lRhHvpmP2jDOGhoKB6Xygl4gpoES6dlHLYyQRikqSNxqkUqymOjS8DcU
# DATA 92VfF/NzyhjjEbb8LRqa+RDonzVxKw/HqKGJ2LvJHaXIk+FAU0d8VKKi4FOp7yKPSFtdBp6UY6cctShFJEJK//gTvsN/9uS6GhlL
# DATA fU7+TKPKPmgN22wfkh6rr5t3asPDgtIFuOU3LvttL+0MyLn3h/RfsktQcYoFPOk/sIejPPt0e3v0F00E/4Wcj19SmpSx8v5rZ/fF
# DATA ydJ6SLnPoPkxAhHm4hCofzk4EtxooXnOnrwiYpFBcFOWQcDruHXbqJe2we/2aBj7PhEXZ5et1f+mivmQlq9gSivd3osrdr9P6Gz+
# DATA MXlo/CPKds8/ig5MWQrmJOWiDhVQatgJmPYp3bDWXPtTlHnDDFswM68xaVg0zQY3VtHCMbQOkU83oS4PYCUtntHt9SrlUf3w+c8I
# DATA 9ffHvoGjl7G1j7TFWshL9McaK0YB+yy5SceZ1ef5Nm0iPvaVRLz5aBpgG/LxmFrwXrgfq+gg1kL5NT0/r+3QrVNN3P0mE0QDK61c
# DATA q6CAulQOQpP8iHn7IxKaHHwPtvxwxO1WktVVVMRtJmbl8lL0/oP7b5TutS+X79Xsf6A14TAy4DC/BLeFGW7cDG70vHYMRDNAaQl9
# DATA u2Suila5Svmk2XboL6+s0wZexWXJyrXL6MukwKRWaqurteXLxjhvyS6xc0m8/x1GalexjhZnuCL0sEVwcHWEOzBnazdZyYvJV7qv
# DATA KwU78npye31XaO63SOdoEiDvLZYA4JcSyUjomkKekc4egbDzAI6VqsrvxDy6dyRDiO/b4uGoiom0F1gbP1dDgIdPXEPIEw1ffqFN
# DATA Jw5iUaSpKcZqXRfPOX1Ymg0kMjX+2c0je/U23m9PEIOerFropppboFNihaYPRO98Ykd19OudXo6+oinnfIAj2oZy0OArrmW/INtJ
# DATA 0eWR3DXPcXF0ky+OZlwXbZD2hxTh3vjMvizSNf17prDo5tQLoYtkYJEfL9CMWiZqpoDG/r98oTRFkim8EnCueNhf9QnF6T3GrUvF
# DATA n+KJreE4XgBY+XriNG8xBn33oNJeMFA94hMqBdjPKIdTbHJ/xrOa0ZQIoAVGCeFFiijmIJaPR32cPT5j+0dHacFFM7FClPi+JE8R
# DATA OEJ7ahagFoU2Ejf8GOUQDG/8sY05/xk5uUUiFT0YoRi4sIS4OJmlK8ml6cm39vbLVqwPjRkPBxxgPdS85nMJENcGH6M7Gg0bsVjE
# DATA 671AP7RXcqQ5ZSa4YWc5iLiMazOCDlytJG9nZ+xEjrEE5PvjuDeaSeylsTjZ8JPo1F3KuEn3BibjL4ZVBMba6NY/AyL7lK4Z9Exe
# DATA T4qRzuM7ipFddZpMnvNWznEq30gfUxvwvjcqyedQaE/WYf/Up8Ph8QWzdy/5/OfoMMthPGdkDIEuBlQU90lhlnIE7O2kFAMa1Vfp
# DATA GmlNh5ikOtqlka4uLS3xtfvDs4ZGXqIYP/Zyp9I+1EUBTpv3mBzx4QvL9AXaC8D6m4SAoPztOSBYP+WdQA/J+ZYCMFPtjJ3a77j5
# DATA tbVV9bTTO+iPe215cY3fXLKr+N7+OpYx7vLfOfK6Ytis3SU7fjEemon0+1goQ0LoDPd1Q8vsUEzn+47zfsnN+sqQPnQ95HT3pcaM
# DATA zv2avIkoRp1zP1g+yGR1x7QQnlvynEeDf5WPWSdmD9VZjD/nUKP+2N/UUAoBl9w+e7Gv+pbA2n6RFSvsUiRS0WRn+ozSpz1hq8qf
# DATA pbumaxqtZo/iUGKJmiQGyt+/kZ0bZsXBjE78CU7ptBp1u5fYlOc/T9a3NivO+jxFdAxGNX2UfG/YOjPADV9JIicJSiHYBguadPou
# DATA jKIrFGSBmzOERnRSk7/AUq01PTob0178RAc9R/ofbq1rS1N7azoLBefpWEHMw5yExgRfSHh6ZJxqwUJcmR3D9Bee/Fry7J/9ZEuO
# DATA 75jEdSCl6u1Ys7J9uWdlJM23jwiscq/QVzHTGih9zfWb72zednFf5uN3Jn9LRMA34NgBzoOHd12Mt10MnNPtHx+zTeLc8k1G+wRD
# DATA KKNOM1DYt+egQzysohs4FlpdIvgXfERF4dGVVHys0S7YV6nOgYcN0UMqHfe6qB3mo/5gkLXJusKfx9Sj/FeAwFTooqzyKwgiZduG
# DATA Ep4EzYy7ndOOOEz3+tLf8zTvH2HPlpfWrl159Sp06KQ1bJsHk8lkPoRo0C+UsxMPXaTAhsiCWe8+Y88T4rZZ0sUEY2Xvp+X9qH2X
# DATA wjkbe068mwQW1UmSjFe73++OTzFjgKBvVjkAml3r0ZnegHIyqn9eX4RVXoRRLMqDgpbbGQbg5c1+r2GDRrYPxBO91yZwPEorL1lo
# DATA T2CDjk7O0omDJ8lgoLMrTaLd4NeHJxmIlufpCCgM0ZfTG+/crO68tXHrFhnBx8NuUj3Kdyi6o764iH7/XRTKceqWF7kNyrlBdwIw
# DATA J+TrvkQGP7lBJqLOGQpzNOwQyvNVlkCHo+YgG3b6bd4LuQ2MGfKUAJUSMZYGGPDH2IWpZiDWHRRikSAEVJy0NABcffm1Gor8L0hk
# DATA 7NlxckrxHY30yvLK6QG3piD+YI53/w6HeXf3Bq6joS/VQxO1YaG/TvncPAs4OG52cjS6nyXVu8krr5w7OHqTpNp2Ht58cxIs5uqs
# DATA tVxZmpSdCL28YK55x8jGqb9WW6mtVFvdQaeX/Q0DAdRb2dJa68rSymp2rX3YPjy62sqyV9eurK0ctlavZcvZFeAnrx202teuXcte
# DATA PVg5OnjttcOV1ZWDq62rqwcry3hVNu++LZpYuY2x6tOdklz+wLbDv/gXR9Li1QpDePFT4OWn2SnQTHVAEUX8LoMtOdKXSBikw/3C
# DATA 317X5B+K0/GLw26hA+PVV1/lV8jd8K+lwgEVk4mBFq4edgnotprP0Z8BHjZ/GpVYCOQWC4RSMKUOiyOmqDZIlPnRv47FPVTzPc9d
# DATA +z0LcMUQisU1KcZWRbH7LwLns0jVhhIp0DEqeI2QwteWKhgaOylEdFayoa048OU4O79+IeKTxnuLqQ30UMt3DOnmyF9PWVZMo3i/
# DATA +Z6NcBw46+/HeUG4RiH1stTSOL90ievuKTmGaK8wbKAeixmIHIFTOL1dX3F9lAyPOIeQ8z6272IiR7DCKH0sR7dtXEB4sYN++u4n
# DATA bYaQ69I490iPMrzEflmOfzMe7PuiCikSOeDlcg0R5krDxuvKVyp72BmVhrX++28s1ZfL5doh3YmXyl4JeFXEvxwuc2UWl1leiQgW
# DATA K65gIScE8h7c4pg7ysutqxiOxSANt9bC3cRzSHvITrhsj6wX7BV+W7Ar+G19pba8XHtNjsZAivjunZsbb979Lg7sdNwddfBeHWFC
# DATA llCqEMpLr2EAOvYW2EedjYrqz8VxezBNrIhLwcEeuYFd5QwxhLtHLozU/0X9CsH4KjIjVZzU+iL+1zwTn8xF/te+jbA+rhJ5nVsN
# DATA UcYvrxk/C5gOkDznQC2T9SSxM4epP3Gt+YOYN47/spyYMU0JQ6SoJYysOtvk9/YtdxBKz2Ht4kjSYKcQbcm5dSI7MKmR4qn14jKs
# DATA yNINR47Wlhij2csYK1OIA4QHRRbRSOS0kgR1QHnNnUr948V8PMDVIST9WJdDzo33UYs4D0r6inVD2F5B7cP+MNMpGmLVcR3dUvtx
# DATA 0YaMobiGMTraD4xdvvWUzgKG7bHel0MtSNHtvgJ3CUZGUHzFSzLq5rhXiw54C8yoiHPR2/pybXUZmJdhXTH6XJgmdsfAVqdRGmMS
# DATA sWe14UMMK0D+au1F8bujQsSRprO+F5y7i7Y6e4tcsMEHDx6oBmP4CtjH/UhMhG9kjQSiRekgQnXFEK8+jJjmpXaLL8q4J3+OLFmm
# DATA r7PzZAWJskKyjORURxnSS6WFv/ym/VRZlPkokieLJ1FkOEHorNt8xG+YjCm6oI3DE806wrfLkv3k4RnPxcOzsLucf6ueqMuStP+g
# DATA l7WtnpI7hVqs8pzGQHEssKXmu8NuHqYYmgqAfyG10E4aeu58eYvCjsXlwX3DYw+E+2mb12lgFwFS7iLELtPhGP6s4X/WSuWyF5EV
# DATA TWauNt9ULawckTqc8doAtw33JoOvuxR4bYOt386FWJmLbPKFmFfKuSabccFTjw0Xi70FpbalEJGA4wznnp98ATv9Nsa5ilXXY+XC
# DATA z7uwvPj92F1MLFeHnWROZ/Ww0x0hCk/JxIlIdTK3oBaTIxBnidMh4l782/d2m07GC/yxvXFzk/+iNA92ogb8W+VfSMvklCRh3Odu
# DATA Mgwod3Nze+PGrvoVJLOoxLJR4EOTFQd+OUls3BxMCvyElNEmHHGoxzW9PD1u8r1c5dmtx/y08I41uidsZ3JpyU3KVg/9P18k+Z7l
# DATA PXuhBHzqnvgCLpa+o5VOPaWiKKNoDdFIykPYIJT4oCABl8rL7QM7TM3INXfiJYTzwgAxP09MxcvOMtG+hE527+CIOrcJcLJQHJKu
# DATA ci1F47s7s7YncxWV8UnPoNlPalxckr8K66aLcuIIJyDMNebp/M3GR/uX7PL9R3H5/pI8Nj+MBphSjBcRBEqAiY7vUl6cpwSFb68N
# DATA p06vJK2jER7brW63/8D3dZLO9rttFOUfeKvLLZQdA0WJmivbGVtwdqCF+sLckx2sDVTnMOiXEOvnwcy5fPZ/aec7mCfB8ZxjFq2J
# DATA I8UcxVjyCOXMLodwRsMJkLVLe6VT3g7ouYgxnfJzpz8eHtoPbmbocU370nq6/V4quYEpvEXSVL5Dn4OdQH6jauZZmM5pAZq6R/yH
# DATA WQL5bc0+7r1hv4uJENODTq8tCi9df/fzmsy79GfjndvrN+7u7Da379yhvUh3mVohgd6ae3LSibhxHFJKVwUmObx6Ja6qlh8F90cY
# DATA lhmZuArwWwpAVuO044DVM4VPLBW4+W8ldzDAZXSSwf8NM9zv6mZ70G31QB4V/UC+eNo6Sw4yhIHL2rVk435GabM5Y540SCUpSrZ1
# DATA 0OkSTIGk0OJkOOTywdot7H26REAxkBB+Rn3ZcR2MUfCydfMa/amJSaMpvHWKCvkYIRaFG3ZqvmJyzoah40qQ5G6mPtyXuqS1mqoB
# DATA zOtGQQ5Ie+bp6r4d0BDJ4BfDzFCf2lvZV/RDggaIF7sbTRZc7mxvbuzM2V5O21Q5g3DTy552PMy6sG3vUxpaKm52QE29a476vKFU
# DATA kmU79TeeX37FTt6cqy4dbY6rsE5TJb3CtUVHM/WAsurl5Fe0wnGkbtTlPXNfUiWtmzZEda9VPUIU2vPVFQzBdFvDKGhpy3m8TMdw
# DATA fAX21ELth2sR7mL6penWoiJm9AEfiLF3yv/9CXsFUVhEMf6Ca+a/zdv3HbkEQeH+TSBWWAu6VbjRGqy32/LXzWGfwoC3hp37oPWj
# DATA r8y+c6J556fJVUmut2Fb3mYCPmMfNEpuqifnlCyhNSiDqjbIhkR8OHXo5N15CC2vg2YgmYdblCa+5ImyCDsfMBqdMBXOGhelCBcB
# DATA e8MHjvQL/zGHDf2yjppIdlE1YuGTqqGGbj75AEQ3Y2iezM8J7E/QVBZ/o3rhb0D7PMyZcwcUanHy4oJRJ8VQPjEN1LUsh+JbfJcZ
# DATA MMwC62GdLIyoYYkhMY2YwDE/oWUqjxYMjd11PP6t3xasJZy1nGuHmEssmbqff2l+zzwJitXvdTolpGKrGb+dWqt3eBJJiYZO7k5K
# DATA lGSeFEzPP5aUdexvSBfsrm+y3OaULqhQlufUHb2E7DzFXgJ3+sjM8SIogJOlXcahXCoDRLqn6iHOwNegndisVUum3rhtoVagMg67
# DATA LVYAI5qmlehd2ZftqpbmUGob0bochFNRwmS7BDEJRK+wHiKxjFrDY053yH/ZdheraG3ISBjpIhvZF2nd5rtE5a6bpqwvyNelwSPd
# DATA i2IJx7JtiMoNRf1jUhppJE6CYUcXCZBG9Lxy5fIMK4KSq/Gcfjgq8Unuio96pd2QJpGsCcGPVoUeCOIFfZuDqKUfLjKVltzk+0L5
# DATA onY5KqZdgJA0ODSbyUqgE6hePS4bluy9ZYhRbVUu5+5eAQSVV96lh8605GZ95irOM6VFTssRWtTeTmQqSrG5eMmryJosOSPxDFhZ
# DATA dmKk7rRJcf3iCcdqnwJ+c74Bei9HDsaRTgtNIAVhar8XoS/ClTQ349NUaGkhUHEUjdYLsDIDYjX7JEK25WLQLMtIFtmNlNGcBGfV
# DATA 1n58j0+dN/T4ev4hHFuPVTYjFI05iOQrAmL2J4qPBGH7dKRRhhORpeH/ePq8rpUNlnsjse+9Smlcy8A27JuN2kkm+SyRisgUqI8N
# DATA uqiTv/fSzTa5e029rqP0jPwc/yzTtd+AHYL2xE3HsNaKFsvjDDY0EB72MSUZKe97ETY35cBDYlK8uGHzOXfxo4dPQWn0PlUnkONC
# DATA oHo5g29r9iYAVDgZ1kgLDmQbMtA5l9X10zmzlXqibE2KJ/O6CEdE5y2mobqM2GLtSAp7auX2TcO6IbV+pg2r6YkD3YZtgVAKeztH
# DATA SM12toN0uNsabvaO+njCoX9MTX5bIGtNuqzKQA2VNJYlvDWqJJjUD/RfG3OtP2qhcQ06QukypQT0rmkQ7VUrzYOzEc3YEi4dNllD
# DATA R3EXs1geJq8ny0sra5curRBd0Gfg0dXkknoeYwE4RrFxSU9Mpk8Mx87aOZnH8tZRllAch52ghWvUCnuOOfKwIwbsDLNBYOKBh4UT
# DATA RAMK51MV9AU2cvUBzmAa1iW9jx73xt1+7/ib+bBqvOjj+aA1zLPCb0u2ZSqUcEoEOF04rzbo72Q8JhunWa7TzvFQyWSsRtHV/uHI
# DATA 0qSa8iV07MlapxW9FXB1mrScjRVNIKtokcecDPxieQn+J318+eWX38SJSTj7Bdteu/3jziFQGRELa7/Jg2GHcFY6vVGfCIeitjGO
# DATA /D52GrqR1aCxBUfaJMXLPmrVJjkkXtlIlhZ0ckG1B/uwy0v4V//ghw01PHYXGn6Q0kg7sEcb/iYmfACZFs98mamsi8Fr5nHYl8uN
# DATA ZNmFTGxx/le2CFITNdLB2eblGyG4ldfticbtGtYGLbV1AHrseJSxqprWaimlhGwFKfAMBd3t0UbthbuaUAQRywU/zN1Io1Cn0otO
# DATA zkqyEkz0Y4ZuSvSEwSMh7vKUXmki7sUYDrYT9kba58StDAlsP3rdouKkyjRT1AOLzQVcTW+khKLr3G44Wp86bTHZGM5n6RIbT2PT
# DATA aCtunvU2qihNZclZftgaIAcAUmtHtTF3ymTxoljU1hROw0i+29NCvJHUJGG9x4mklxE8IHsS3CzTS0sIk4Ayai5ACJGc0zOteswn
# DATA YE9agypavhp/7k/pBx63J+NRp4uw5+83x3nrOFOrWTvC+6NvOxR6Obm6VnT8WhA1sDuOjjqHmPAH82O9T0wWxKxTxr71NrTN96P6
# DATA pzqV5Tig/cq9CkfDdQQ+/AIEqdIbQ81T2P8GEVP971vJxsPD7jinwpiNFjfQYJjdx5lO2mP2OlB7P2eME5RE1QHCbkYLkQy32OWK
# DATA s7J0FqQPD1Ji7ozqVZ9KjDrh99KStSd03vHl5WW+SlnqX12KoJnzxR2L9kWkZzIA69Lx/XbQxcyY1m1RC3TEDt7QSLVKcvXKldWr
# DATA BQldhd9QK8V5WgtX8gHM2Gg47uFqtAsS1fKM1nBpshJ9KF7OTEu1QZdMBWWlvSOgj5NS5HVeO8rPeoclVQ4msddXyH8aKQZOMO2m
# DATA MDiLST2W/ViRjcN74W92J7XgGwepZXcmpwhUQmWjoPpEeR+r4nYaBUzeInrExvHqHEF/G/bbza0Nep4Nh/5zkX46pxQwjlfSLbxW
# DATA IozkYWkZ47pU8fc73a5VvKYRFLWLGz8nzVAmmUCBoIi+IHRwnwI06CnypItpXHHsJBaS0wb9g1sfqAxJcDz0zVHSJXkZQ6OmoVpk
# DATA 4uEpU/Zj63W70zru9WGrH+aMTqgKw6d4cy1fXb22Vq61M8qTnI5HR9VrGP6AXclBfOQMn2n0i9iI/0Xtd6zKPWh1RiWFg71i8Q/h
# DATA lRi0caM/7rJkddTB3OAnLPcnJOPZYzD2Ru+Nk2qEptHKm2vkNv7knJhX6Y1Wj5QOOHS6Z7SxrLPnunZ2sLYIMHUKdW0rpCrqS6gt
# DATA aUJHq1M3A26zxQ9kpyjXR/QdtkYptjf8aNcmViLuQ7S12bRhQXwP+kg18bOtgLLsV8EaMqvJe61BftK3NwVZSaH/417DRU1nUH0u
# DATA 1CjgUTb60sgzZfiXE+Jhsp4IiIMii9PW+6Av8oGJ6BGUCJpFN8qG3smYin40BnEJ2jrMOgN0n5H2DvsnGRkL1dhqyTbMHSG/vJ9l
# DATA AxaVIyvfbZ3Bf4EN98eUT4FHwqiZZGBG5HibuRpETTVQZbvb36+wf6cIYfOCzKvNZTrlAHzqzgiz0BCe4ldkmd8224JJ6fcssd1B
# DATA xVaOU21fyW2Pez2SgYLLs3/XuMYa4pgyihean7927gkFUMUyx1LOCLG9flwEU8KDMMbPff9SVGywVmEyhu7ru0L8iXqL5GllhY8e
# DATA ihht3Lpesm25Yr1/MScSbN67+7aAxb6gQGOFtBO9ZfXm+NE0A39qZiKiE2gtwHJGs/MmFe1UV86AKcYKe8oWCVROU84PXbO4K5JP
# DATA 9VYyhl+cfDHIFrjVcHv7UW+Cwln9I4G8fzLH9Bk7TjCJlpMvTlNbUk5aTNPZZ4GM5hqpsYXCtA3fEjjnNDcqc689ADWdNCpUKMad
# DATA /IT4YNI6yJHbdbPjFuVtRU97tzFDznSgsWi1iBgKeJjCn6SliciS15LbGSbnzR+QLw9xyy7l6675+taUU1/fy9NAWdKwLtVirwu9
# DATA WP81TFzhXMo/jS6udadznZ2hELXvK7ovE8xKyrxJuLIfzoC7jlvw1C4iYxT6Uil75CWhoeFxt39QSi+lZY9i0ZaHEhaCgXdxzUqB
# DATA MquwxR2WhfNWUm+024cLQ16eNpFTkwYQpO4fk+f/SN4Rf0BniMfhvD6NbZopJkVt1cBBw1pz8l9rhGKCYw21yMJI5lv7KsAy9BYO
# DATA +DdTrvmYIh4///nzn6lrwpjjC9EYEQU5S7sM2ZsAGpCniweLpWZhqnaOnkXapyDGY6dwb7q6ddg0XfjP8mcqV0iytByVh5lCcRxm
# DATA Oi5YMvLU6ERx7gdV6CHKKtE6zp5hmQ51Kdw4AqFswQijcaXTH+fYL+sxcDI0q5wFO4pEQ5QYSqZl2yeB38dtxPxuTtc7LtyUNDb8
# DATA S7oMj/hi0jXadY6zfOSVZaSfSOmCZCFKtLi6NiGFApucvtG9k5AwtRXfI2w8RsHj7JvAXr9kr1G8+f5UGKsGzPwlYuAF5I5OgtZk
# DATA UDQVBd0SPNYivFt8OGwR8k/kcVVli5mwTqhWjeeH05QS4R6Me+0ugrLN7Rpp9+ql2aS/iCYRntLCGf1nb1qeqEn5mpMPsDj7VKWb
# DATA fczZlqxTCl04yJcAJ9SV8549IhxybOan9EwtgwVCiKh/1NBjdEozGaUF+/yxm/3A6WCcwNQOFVKy+DDsGvyrySTqlWPxeOpU/etc
# DATA eaacufmVTtkAgyYMd3gh/FcOI5sIdRqmfk4CNqPL2gn/UK0kexzIaSSRdDC7pWWYRlflZNB/gHpfP88xQAlFq8PWkK8letkDqzFW
# DATA Eiyny2RrfNAFEYxEngcnffiCUjfV1WGrd5aI7QWjDmqWRYdb6TDuqgX7jKIvoqkT4dqCBUn1RpgIzhXLBcKuJlE61gcpGVdD3Ksp
# DATA OqtOlk36U3zn0XaBuV4yvjKo+zcQFFNLVi6YfrIN4vcq+OtOc/vmndu3vp98wL+U5K4f3L7znTu3bt15zyXJUYz5arOp+aSXvtQ3
# DATA olg12aZl12R7B9l8m6Dpg/ZckkNHYLnrgSb5J4UHyYX5oNs/O+WIQGpTQvmm6LKnreH7pPin26rh5P/58NckiKjs1sanH/eaEtdg
# DATA g93rCbKKYJ+o+FCj8Vm5B4udZnUOQvdKWWfZtVMcqk+xI4y7Ghz/x1qjdUb66O74WjmXkSSED3ymxdQa+t/xOUyTy+jFhRBXea3V
# DATA ZlAQ3iBmE1lX05xz1qzbIhUy6QtKzjtBkonlAAq/Gqsp0KmY9YX8qmjxgbKe/Qu5nuFqM978j9kFLQwFxcL/AygAwWN/qrQb63RR
# DATA 9ezv+ymgCOBAUgiJF10dAdj30oRqBwzJ7oYCgNjfj7UKx4GboxhOq6/JP+9jK+Bw+seYjekJLe87Od/0cyucmebzMt6FJHboF+oz
# DATA JLmzOeorMlvJgKt6Hz257oF000GE66W0xHiW+ZrcolhfxxmgirSDxS8Rka6tk62WKGRwOiWh1JeUmu5DNvgoCLtH4XcR6u4JMPA8
# DATA qXZbAVKKuLr/EQp+ilICfFyq0FgqifGXpDwH2DnKdoDBoYR3JyFEj4mcvuKE4SpV+NNa+MGUadGAMOs6qFM9lUY5MdUjQ9Hsr4h7
# DATA QoGKlcOx/J+UW+IrQm/+uRd/QF6w0GTYIKMpha1hJ58wWfqxDECcYTvD7BjUHdQf4oPm3YpNkK/tYTu66eBhwuZjFXGeDCjGiu4a
# DATA hdfj1hrDilYNMkh84+9HYrkMHFklgt+nYduqg1aeP+gP27XRQ0Jzs/CDKgrqp8LoPBWZxYooc/gHguy4cV8uc2Ofn1BF1LtDY+U4
# DATA odoBk6R2rKAHFrpE3pBL+7IbUY0cXX2Y1ddCQ4qXii1DS1ynd9yQK7Sy44ZKjNm3rXA+EbIzgHZgp0LGDf6dzVsbOzjDgbBrhmsd
# DATA LpHbEbp0p2tqd8h8WSuz4R4r+qO4TiAOkHdPiSad/GXvKUW802tnD2ecOc9/XkGu85PEuKRrtkXo+zFGnqb7dhZDoWEiT0YsUIiL
# DATA zo0QqBlt445rNhy6U5tWMGeLZ0ygaFCsbakw6rbQvNCL790c0mcyjsMhwwVX8VQmmipk6E5PeBVNE45YVwR9A3sd5vkRYYw+cmQ3
# DATA QxQkzBS0W3YXuTCZIx2n6iynllkYc1I7mG9YmarUec4B+Pu+HDa7d8UyUTihOB3/5lIRHmlzz4Qg+XlmuGPy7PYGZ7PDdwq8joiD
# DATA HGezevwbPp6J5v8pgjZbF0HmOJuLJqbThQVr601M8IF5icMnkOATEVrhj3kSn9npsoONuBacnYsBIBMczTVRalWi77366op7sszc
# DATA w2FMFq9/dDvLAjNFjHsKIKGdzmrUIoBgHBdY7nnoPb6sTOmxNufa6mbUhZvcGqKF8LpIsqstw/2RLVj+WfGxZGv5kKxTNLSEKj1R
# DATA ScGePQ1lRvWVb4ctvr7Il1oCbFq9tChiNNIpBfi4smU0EdmzpxW0RmnbHdd6+uxztuyz1vQkapULO4uCkMzH7+aQRxmUV6hfKfHT
# DATA BE/OuEuIHnraH/FHcCo/lZJ/0HGoTpKPUMz9jaVwPBEN5jH07TNKnoMD55wpokKQJmJmSRRCdYcPYr+ybkatdyAmKPCB5z+pmbzc
# DATA xAfQbKjlFCs5n8gwilfEpRciTCO9sCmHAEFl15LD9pCcRY/p79q6pLDfojfaEgQ7ttFsggzebJatmqiiN1XW+1LaH2RDFWZ0eNJH
# DATA u0hDQBoRqI1kYTQW9gURfzRs9XLM6ko4gSjjVEXcpjr234wiiMnXMZBAZVhuDUmsJpeRqgSsV22IKUZgJgQl/PuYMZiZuaWUayQ/
# DATA qfJWklTNnaMz64HDshArMHgoCPDBc+k8d208OFYpPhGWtDOqWvmhMTsLWtWtRwpBumrlocXLKstrgj4oplPvsXLFsn0shuLKo1vi
# DATA 6cYPVaUD9mQVvJbOx1+qcfBbZzJGCFOo19KA4ph1VylW2cSonCGiVFatqnjd60UFVEBlYQHlgjT1M0ZntMnZk8WLv2EOoqlf0Tht
# DATA xZ09JRDGwve88MXvhbA4RdDUviACfj6lpaE4OGEQ5PA4b6BRferYgNKmdYzDU81qFJa09nTVidYuKG/2jdyWNdIZPSUqhGpVwl+B
# DATA ii26VWukRNRNTsc79ZOERdv/09tAVMnqKaPKGLIryr64bw0x91KhzfyKpP/QDSDUe/EiUD0B5AyqUu7JOT+rIDNfdIbwMKkq1M8X
# DATA aIR5tkschaP2B0pJn6azp8ihMScZOlV538/XS1e2Drq8vDSTCdHxauhN5UVNVdZvh9L47eyVutBMY16d4rd4tWYUT/HZl7L0D5a2
# DATA UsDjr5qWSAzwIx81Be4XVIkxQ72oZo034iWztqqpIGW5H6OHCGCIUXuUo7rsGaesavo6zYcwpk9tYpcRODbMca4gm/zA61jGaUFG
# DATA EeZosGOi3bI8S8peImDKGiyJxh1RmrWoUkrQNmTvJn8wC4vTHg5jRNOVvbKOP0HvMQU3HF9ES5w0i4hu2k2NCJyX/MWc3qQIHXV3
# DATA HtR1p99WJQnWfI4eW0JPPSStoEU/IUAc7sbvmr/e1qUaJpxHYx0iS8yHCUbIYwb+CljB+q1bLlaYc6GpkqmRasxIIPbrgYE+I3d8
# DATA H4NZbxecMu6vSQ8r/Y+mRXHQBZxOaHBrM4pojgJOBNdGMDDKBIejmzbKNqO5CULDfLOJrhaxBHNzcgN3EZ25kz15BhRBMSBSindX
# DATA r59OJ05bAzLTyw+a+DLjyIyawcyY2p6vplyI2AXOowgITOTEJsg9XF8elIXZel2cc2qtIsoPFTswfZgx1cs6UyLhIRdkGlOVOMsQ
# DATA IMXsmBJVzB32RRbR1VqtHJs5fGzUlBdNOZLz2CEYck36IVXM6Tg7k5BpSS23ZhfygGm9VJ5nUDErgUWjheDiU4do6PBiB49nDLD3
# DATA Cr5oygvnRJ6yqEVzPL0Tvv3Bvl1iidrpxkX4QMRQ4PMY5YNStIFtlsBiF+GKSHPzUR49kc9p31rBaWT7ecW7tzJ8xlQz0T9uVSHF
# DATA MAud6Qjp1eUIAxMNuBkjIBva2mEZgfv8tKFVklkj8ByC2Sm60xuMRw6ODnkg1c3lK6qh7Ixbd/we6WVcpuQIOcNcp3BfigmxknoV
# DATA kdk0g5WTrZ1KzUVBc23ZqZ+T3Tsfufoqx6xtWmheC/ctd8DJLkJFrW7QYlSsLSj9mnG/j1iGMybKtaVaa0HPm/z8QixFm47r06hH
# DATA lSrNkhasfD5RNqqSGyBxzxhrYK+d3kMp3ZTS03oa8hD6ITVndMvY130prIIZHwiXSRWJkeZFZ1Cyyvl91sc1/VSHtaL8IK/OVN4Q
# DATA 1ZIj2vv1eLobVIBg4Nfjjngo++vbROuzNrb2/nzKcuGxqG85ppII71woVpq2M7Xcyxmb+AfDzIdzi4aoGfQSGq7qvpah75bCLErx
# DATA TzpdLF+kA+pmZc4+qFS8f+5uzFwr51szl0wzzzlsBjM/TUI/frLY5ZrjQXWSFC2vWAmVpvZB0neZNZglsHVOKQFxfmaQCeDvGnuT
# DATA 9VB/KC1ZuSSaxF+bTWuPSWxxOWhTJ11y0UkXORveFFcHK7xnHpBmDMv+glw6KZtxGLWnO1ITRwj6URpUVMJFh9h0NdNVDpJ1MYau
# DATA W+91MNyVKxFDpEpwiD9LIQdw02tp7hvLaWXuEUzOgFkamamkc181vA+o55XESdBlFXOelwM70KzkXqD2UkYaKvcgO8B78NLAPzlg
# DATA Oh0HTfvwKCJ6vl8Oz0t10ND70lwChE47aB+OUxk258izpsApWMTUItmwIy/sz9DpopMNVBhyVn+017ffRWgnSmf2QztrWyWSK62Y
# DATA XsKFn000f4az3G1iA8HxtjBsnBMGzmhmDnnl+otJC8rHwVEtglRMgZg2twCnzK36zrJKOW3SwOD/7DfGz52cWyXdOzqzPp2eOyMA
# DATA gtecdJZOl9YDviA5bmNsNs5DYhWi2XBVLSTZOuXqKZlzMizFW1tn+Gyix3XJflWO2bbrSWcAM4z3JrXOQMv/2haGpNYBkrfQJoom
# DATA iRBsF/yAoeBCQDW9XwBQTRUrlKonzM9TFDrki2GwP+7zvcB9tEdwONE09HFuwQo7KlZ6yVPnArd1Xh5OdWtY90xjKV+u1i3ePAmX
# DATA TPwdbESlaJZHKbce6BpWI7P1hoUF+G6TSKnZpOE3m0ikzaZMgBPvx35cCxbMVgjkhHhbhMNUnyaeqT3+b89/Bpv3U46ZKXAKnBlB
# DATA Qp8D/kIZxFHwY5AKCyaLQKd2zvJRdrrxsDMqLTuDKL2LVEG9ryRvZ2fyF8LLy593duQPQvj52507t28ShBc9LduxrJtkxKJ0XZ3e
# DATA YXfcVgiKlIMrryc9Quyg8SfD7IcMWMQxfBTOO+52E/xA7Ruevlry7N9NpO/zTxjuR+BXdMBRxUUA+jlHSlt8mWOP3ER1z3+OSHUX
# DATA Wo2/+v/X/2B3HXTxxITtUxucfSPfQJCNq2tr9C/8z/936erqqv6bni8vLy2v/VWy9JeYgDHG48Dn/+p/zf+9/PLLuIGAK/L9u4oU
# DATA pshcleiPzZIdxCAdZt2slSNqGgekL9dWaq+t1BYWdk/Q5d8uSDk7k9EJnA+ETinxZIQp3DnG/CYnWXdAYWsnyDYQ9xTe9sfHJwtU
# DATA SKtSye6NrSqDMh9lLQQ9o7tvDKk3fZSU9slJ634GvcswEAWvmts16Fs2pGj9NhylB3iEInBfr6/9Bw7tw4EQoB9mh2MGEkEgPpQk
# DATA GRR1AYG5Zx1FAd9Id2eN5wQOI7vT6V+I0zjhfIc/zP8D9v+rV68s+/t/ZWn1v/b/X+J/6TjPRLBOry8swEbIR8l5sjXs5KetG90O
# DATA KfD8K5lQ/BNt61L6NwN6uHhIZdLydan7wwcjuxiKIQ+yA76EKesv7Ny4s0WZ1u5QVk8Chv77rLTHWdJy2jl1lV7Adx/P64ghCUKp
# DATA xHCo5GpBCI28z+vi2l5cAEV8aGYfe3g07jHSzzAb53g6lob9B2XJCadykPcfJH/91/hPTVLmOdAK9ocoSCaF0sbShdWyhwOYoPUR
# DATA Ve2hLPXBB4nz4nVKC3wTRfVyOaifH4IykNeArx4jVgE0wnOqnnzwgSOLz1XncrKsRiVFRTLM3UC3OifkcTolLaHMeFai2knj9WhT
# DATA 9LsMMz1ZWGghGEeiZxzUw/sd1EFKTF0Vymyj8sKqNUC75kuLP9hbqr7Wqh7tn1+bVPXfa5Pqmv6xCi+uvdY62HeeqL+XVyavLNZG
# DATA WT4q4Vdw/jH9izVxmHalf6Sy0r7ERkHMA5NiYX6s5u7byepKGeGIgTJw3QQrdrNHCrs6p/iAgXpt2DSdFqaou67AOYFuJOH5VEqy
# DATA yyv3U9Sm0Msv4WmrtQadXdxxeQ0h9O72Oj8ag76XPMBzsA7bm8Y7SSby8cXFZDvLx/BtyrqYtOjArpIupiD8KsqbBj9HNHqm0r5h
# DATA IgscTh+hT4fZ/f6hnKNHybBzfDLKa3rZdIeBzF7S+0s9LasVpsn3p1I89xLiJcnhSat3nLWvq/tckgZ0AikHn4Fd+3monLGoC8uJ
# DATA rTfMDMKCFkwhQbPj9CEvqls9ZNrENaskatfWzabF/9R6/QclDDJaXkouJatXr8B/r11do3MOnWFpa9STvVqtxhtI4vuctdlFEarf
# DATA bSfHwxYMh/UyUP1h5IM+JmLBpMgI2jgGsQnWgWDKNbhjDdYWRQrVWp+zObeQelqHGuORgKydRUYZrEN0OuKlpjGKGBRbUPX3XMzD
# DATA mkdeiYLZV8YKpt1znPNJhVbiXGbPmrzJxFlmYdZwJNVQ4iydy5LBmTfEZasT40WIpC7GOK5vbVrhbp0WLOY7eDFz1O33h8RAmRTa
# DATA 65Q7CgHHKWP3Mi2mrgjdKeDwbyTnCJDZQrN4HRHls0kCBAUFgy+pyuGHJuVkUrE8YJEJVWBPt7rHfdiwJ6cwkrd20PWEaGgKk/1O
# DATA f7jJbCnKbhFhuNcmY6PNeYOHakMddlud0/y6jZUO3eKnCDkMq8DuDaYJ86lz3X3cDjKAfRgAbIVDxKuDphYvJetJu3N0xFDMZKgn
# DATA yF1gOe8DxRu2ipmjcmBjuBcVCdeSS4vJxLkck74B6fJfdAfPZznSAr6QI0DeE99s2OeAdQLS/vpznkrWR539Yvj/1J1js37F+bGt
# DATA uj0avWPseXEEn7LO+xUczlY7+ow2rU3CnTjjfCdq5Q6Q+FjjfK+U3q09hqUBJq2ww1vD4/ucLLuBqQbU/PC8cOuI2wj7BsSQc5co
# DATA IzPZZ8kSgf/HmKuixDLvGzVu6l02jb5RY3H3jVo+6KJeV0sRLjt54w3MPvZ6I3kV93hgEwYpdjDChNNIjyUtGxPQV2swWCSbOw8x
# DATA X1SCtVSqDo7Tco17s3VcLp1HLyBhED1GOtwhwqzreYKDsHZzfXf9zfWdjebd7VsV0PAf1pOVyox2dhk9/J1OF2TjOrCe5hJiPnfa
# DATA 3cx7tcqvgvYmyJXyw5PstMUjh6+XirpVruUZwhJvtYYtICnGVqC6sLQwvSkF9R4iT3O/hBwUs5EBtYM0EME8oU/b+kxJ1tomVcVj
# DATA XAQ5XwK5Kb5JIPB0kM10/p4FHRSRUBRh9pbY40rDDVEuybNpjNieJ+OvsHP3zZ0b25tbu5t3bjd377y9cbt59+7mTbf4+taW+DRU
# DATA guwMU5rb3rgLXaZGjQW0hhJFiSUu2EdeWgk21vNbiaO2qtKUqg1I2wy4ay3jqSzCX372OT4iMEd0N9CAGD+1IHDoRu0LSittICYC
# DATA uIy42fhXz35Nl3JxoEgf3KhGIVdq7h52RjfIOSBZhmPJGqmABspYhRG/Qr52tJ1KrO3wDsejvc/50M4NCVRi1FBRevLk+sJfwP7T
# DATA NLv/z2oKnm7/Wb5ydc23/66uvPpf9p+/lP13i+Qos/bKIZhS0qCZFfYtaRSB+cTRsrI2aGCUt1CugZBTXl1Tv9AQpP7u5wsEGo9u
# DATA T93Ogbo3QjcCVWSYqb/w/k//rXOHqCej7HSA+h03OB7CkXTAEY+qVfQFwcN6QTfNAQyC+MDeZ+T4S87ZbME9as+DRKqAR83v22/e
# DATA unPj7bJJxYiAo23Ow9hGGADJv8XJGK2LR4ZuJ3hSBG7n915WJwueEAvVdpqbO9sb3y3Z4N8OGrhKeYq5fGLJbcxtYindvP3u+q3N
# DATA m3KqIGSGC4floeIyCpr6EIrFgr5/vkRTBQd4Bk9L5UkUnnzp1VfLs3pketJ8B0+rNzeaW9ub767vbjgY+nQ0yYSa3EVX/NxF2rdw
# DATA wfF555Wn/zqps+iJkEi0sJOTxvIZoLfkq0BL0dUVwoWYsQgq+QaTay3wpJROKzJmhxtG+1W6v3ZyKeyuKal6zBGFkhhCRqB+4yBW
# DATA ltauUdTuvXuUh8kui/GT/WG7dFhGe9gqPpKfIKUvr7zKgYN2rfI808GBvSRNUWlxDbGzdFFsn3QENQIKKQ49I9RkMoyTjyVFGqUP
# DATA BWenzZHZLJ1fuiTeCSrglII/wqDiSbBzTXMqifvF8+bEZws4z/otNVe3199d37y1/qazjVVsM8fL2l+9zW92shEacHL7+7e9gGi/
# DATA NZ1RgNiDjRypP4dDx2fCIkrpST8ng/zBsNOmKP60h26WZSddAH2DDaJ+b+Ep++tingvc1Zix259p1b9Yup10b736d63q3yP8vfmz
# DATA WavuA/8CQp2kbNi70KRL0HnB5BvyTFL01asvEkS8BqvU6KBCouRlpX7YHm16MmSBUN7furNNHsyMv6Bdl23XIuv7+k9Mt0L9sPcx
# DATA x8ZSqLj0Ub2ituA8hSbUqWpYg9qG8KZGmpu93tAYIQpRZLpmM1gUSYHmAJ7hb2WbU78VqKj6/aNxximU8MfRsHVMwocuDEeu/iqB
# DATA afPX6CUe/sAbll6E5bgDe6mhxqKDsIXaprX91u7u1o60vL3xv93d3N64mTqnjrbZDg1ZV1TTwOm3tu+8uYFsDMQstluoXNOgTKyP
# DATA Ryf9oeik9SR9ExRqYDOEIuerf++tv7vRXN/a5JMG1AvyFY+W0jMhyKXvIXKppmA2TEkv9tLvVUF7edAatrM2/kV+Xinsp9oS/L/l
# DATA 9Hq85NawD9x6P9GzitqSZ7VEUicBDb/HY28d0IqShr6Of99glLMuBppXdIrInC2oiFbAChrVq9F/sdw1tKqCRq5MQ2JaI+N6nmn7
# DATA 2lGGjGPGHAnSNLBPGSji3ouPdkqqLxAl2qJb3Tp3g3+wFY4uttSHa/331X2S0A+Hx7QOsQNsV0CzKwp5jSVEJxn33s8be/v4Atkw
# DATA d7vEw6G3dCOjmj/ot89gMrH65Qa9lqus652jEj59fe0SpcLB/5TPnUm7HumXahh6NuG+1AaYu/TNMRpsayifl+g5KMMTPc3kT9Yg
# DATA NzJOkC3F4e0hyMHcULk26rNdi6Q5EObMdLFz5wcfKEst/X6p0Uj7dLNMN3VcqKaX1CutX1jVolNvDXFB71m3CXgxUUkEkvPDLuxB
# DATA RXxEjzj2yUKJiLtUbryuiVlddjd42YizL7YGnUW+DF/Ul+Hl6zDwkvRfPVW+mzgCMU2XIwPQMDHX1WflAjz8atFVuVUXms8b68Nh
# DATA 66zWyelfASPIy2+oi3X5tyb/Ql3o/EtuJWynHOuu/UmohuX2lvbfYIv43D1eTC9TlGZ2d3vzhopKUI2JdR0YTrlU1iYrWBffXmXZ
# DATA ktiJ0UJ20bDmjxDFUFunsNRX7KvIOPWf8dOoZYoOh0oCZQgZEVOzcEIotoWZDxCAuw0VS3mnPNsXTJlvtmosX0cuQ/5LpDJAgYOs
# DATA JCERRg8QBUYOHeArHIVdUQ5WIhIVa1ChkiHfsDUMejTtsNxa/+5Gc/Md/G8oT5FqrVT/2m6Gin1reHZTxZiUGF8E89SqlIpEETTk
# DATA KqvgR/0uMGgntYKK3uJXZYkKVyYxDDgzHRbBjE2ghHyfRs6Dhi0+sY00cv5SKceMGhPZS7ISTgaqFxHcg8wodBcWabxYF2H135ey
# DATA 5U9L9OeC0rZJIhrLukTEZVKh7hO6VnZImaQx2K8qCPTkR927X9aUuYdN7ivMQSyO/yVRyYOICVztGdWin5MJwRkJKDSwsMOSHojR
# DATA VsrzdV5g7qtVRvCsVgegfZCqkwnCp43Ex70oji4rmgN6DgtKBJaaSZAtF50L5UyufcVtr3IrPe+O/tP3Hi/askj16zdubOzsNL8D
# DATA OxbFW04PSXo6sx20ExrQGkrSUsR85IvAsrb5rIX6wI+zNtrY76NGr+aErY/Xk/ykNWTvj4Qz1QAHOrPS7yL3szzVOVcXahALJkln
# DATA HE1Kkt+56FHiDQ/Cd2zzp3VrZGlk30MBGvBkQSWdwbZMp5DlUMKxvKRCprgbNowz1ZVxM4KVgr6INtQfnSAuf0E7buot0eUrCVUy
# DATA 2X3sialhS5gWQSn5L+l8rmquHDwO6oVg4zF6yXlKSwWTcT6ZqBOEB1T38qfupTYyDSoM55cuKVasIAlsXVlSZqqcQroqWhouXeLl
# DATA m0SUZWvqDLCd3TCjdZyn5DAFXVcEneLY4Tf+M6kkAdlUhGbMUenrjfDM7rW8b3LuutlbEM5LZYd4B6Ob797eubuF5gGta4aWIEzY
# DATA ZOOEaQy8igOARwFxMWNPxSCCq6o2WYQRVZyVCY8Glp55pGjVIUuh2v6Em2sOcISWdaw82CHbzqQPJeuL6uUexnmpL5vDip87HXip
# DATA 4fGfOaf7xp3b37m1eWM3Ms327FIo2zmcbSM0dHSBVjhdN3++rupY894ajVrIvRCRIqQMgltPVd5DN1GyNQ+qEZkCd2TqZdjPybRI
# DATA Natj6EBbwpZJ0YO6een/be/dm9u6rjzR/puf4liO5wASAD5EyQ4ctEORsMyORHJIKokbRFAgAZKIQQDBASQxMqdiZ3o6XUklNV33
# DATA j1tT1d3V9966fyuOnTh27HwF6hvNXo/93ufggKLd6YzVHRM42Gc/11577fX4rcZN3SZMcrHo7WY1BIwH49KWwwii3RB/aFrp1pDh
# DATA F/CXkvQB5NDA6oLNvRRxUuYspkyDt4i1gEyaaK+qHN5dZcsBvteIKdIBcqo5FgVKJEDeh6g04xeIJzRTZEXqE7RZki/g3m561XHq
# DATA 1q/N/5/DPq89DCjb/ruysvr6qmP/XVn9xv//a7P/7p0PjsTdewDGQghOIU8b2/N4OO6d9DCrbttMb0MueBqDH+UrFPgwqdDTiWHd
# DATA 5SecHlUaY4+PBpO+/AKIiuIN+VWFA1+rDRku/FexFn+v/i4oKPce3WvtPLonGH1rY/vh2uZWvLC2t7d5f+thfWsfIx9QEIEcNeP4
# DATA R4W3quTu0YgOJs1bxbe81/GHm7XKzW/FwMcqD8Gid9RvJ0m0gduRjhp96qjsBGJeiCEOhuMzcEZijpVq6+PD17yGE2tkKx+9Hf1t
# DATA dGd5hfwq2SkLcgUfJAcHr7316sHTpaXywdPl44Onrx83Y2ZhnhXP7HpMA22xap2PR8eMwDzasEfQE98YYQRGpyrlc9oSGDeFzAWI
# DATA 7hGtrt4OmifmHyC8SSNUlVRID1WIe51BO1bnSbHSh5yxbJq2budWRDx/LEB1VliwJg4Digbowz+28/YeVAJAE9gWWH3voDU3rsRy
# DATA wnB84hH8FQPrUEozcImE9ISYlll/QoOfk5IMVNT9fsFJSi12zNJT6Q176334JPZNDKhP40mRrxJj1QPDEdOrHYE7/BYabPcTLfFH
# DATA tPrdXb6QvxTfytXeFaieE4tKW1WjWl5uSjKmLHNyItFyhdQvf5Pr0peuKrAsq0u0LJVYXq7gO10BdcIya/yLPPC18t+LwVZa/63c
# DATA vCUeLbrPijdp2iGX3PwjZQEOqYSMIobDjXSpGVHQiCW3mblXsXGTmwVyq/LdUkOOACOAJ3n6LG5Ha2/DlX3/nTiw/a7DDYj3KCCv
# DATA bA0nbwP0i7NVwbuGZ6IacmBVTg5qLF+pf1FhfgejpZXV6Cb9MX4dANoUrMayn01Zl5rfd2hlJXgxy7e+mPaxPWm7PkPGEG5Fy0Vz
# DATA s0Hxoj3Mq9EWryfUJzbDdx2JCDZHH/SH5Jlibwfpq1JRAc/AWN+LZ3ir/WBXEuX6bn1tfxbFluSdI42+2rdS6CvglpZKbIqUXm4V
# DATA PTU2ypIQQ3P0HrdZ4mcwtlb9h2K4xvete55K9B682xucbG47WzSlf492Ntb26617j/betTSd8pXzXrffYb7Hq22urfRKQqwOcElK
# DATA CkiMmY5JijQJzEVnX8NkPISlTroSRJnXhVIS06VP+9b2fuvh2tbafaU6UvrCjMzjJrvWue09nq1/shi3bsEqE0avm4diQP7CxOUh
# DATA 5EtaDQSGMsrYmFkLJns0FUxQMYMESaljOfpODVkH/liEb8t308QTpy4W0OHwDggudECjo9JyaXnlDeWoZHteYbOhBo3GeLxpXeef
# DATA sfNvXJFeZLb4Z3pZZdLBKgkC/g+GWIDIfxcLGmkO67rQaeexi5QeEjtrir/INs3qqYx7CChxJIOxKGxBY6PioeCZVExLyqNBL4S8
# DATA kz2H69sPd7b3HLVtgLP4tzvW41LkjFTPF4Pqvjmb1+IQLGcDJgv0dXiM2VOkf6TvC64pQRFnMFlF0PKCI0ISd22WeOJQuZBB0cm1
# DATA yTbelqRJK3GF/IFspY1mqCnLa5brCYKDuS011Be7XpgUQgFB9zsv4bxZV4CeC/hug7DHm466F3+T6m68RuAT38pDayqbaModIR9Y
# DATA ghCWBUno9srV+IEUgDQWJHNPnkymImkpFH3A2z5tNqXWwJ3bSxzEMVdYRq6J84+6aa2kwcBINO6i54yj1C1aBxhXkt6KxJbjgg1x
# DATA nwOvEr4l1gQ3Wy42lpuW87kEj2tU4fIHnoo3RLkb8Q2Djn4yHaJoQAWXzGQ1HfkYB1LAkiUpspJ2vddXr0J5IdBWVRfYVRqiFZdY
# DATA vRKbbAV++06E18oC1iSvkfDFzF4evxoXczMW+3Jozhx1c7kq2m0GFBayGCijcFLFOYi6tFel8gkjGvG32nIRJ9+Ya9NJi8lK5h8p
# DATA zCJD7emCPdDkSHvGP7qa9vr6NCoNoSWm4VSThJF4Xl6OpEeVt4P9/tGFRSbqtVrno0zXVyF7pAcKnM2w6U4JCeANp/qQATaDnxt+
# DATA JbZp1m/pOALtKyqgoc1q0E1CzgOVaYg3mtpTycwLZJ3v8i1Xibow57HOpCgbI20i6jVYcj7poj6QddwVTghRXAjTBee7tsjDaI2q
# DATA k+AIKu2EVDAC4sRhDLpaTDnmtInkUaEqiB9IjipxHIkvHMZnvSRBfx9rMz2LcbBChONBi4sKhS6KR9yz0+5T2YDMnErle50LuQ+1
# DATA 3YHDVgjTo4YhAIykBTchvmvgxUnfFvQd1b80W3eVlN3NYQXqSqZTrxCyWW0ORmHyTxqEv/eNCaQWPJ2LKcxhJYa5OulO+CFek+QS
# DATA oJPUCCFPduUaXIS0LfRuwy/dhOqoQw29js38EuM7a1v36yHGrneUbJz6TInBnGc+9Vni7tmwA7hyHS3/X5mdZrFSJ5shi7MLaY4x
# DATA GczxilKt0Vn5dpCQZkq6czFpVxTO4sUhfizvjikidXrX00/K9LFURsNRQTTvhgp5UnPQ28+vDw8KKYekllfJ8FwHJKrEe499CvDC
# DATA 2JmejRLl8tYdJOBM1E6Oej1SfEOUHoCU1FZkOvIcbovcADJzmP/DOPYcFEIHKe6BV+ybBEkvStAzRGW2/0FjKcuYSn3cQbOy6SEG
# DATA 5WBt3trTrneKA5mJKakpwx+/vZBFSYqPXGlA3G/4o8JwwCWXl0b88ToVWjVw44Iq1In8Ct2Y/UYlb1N3Z+s998YvS+c5WFQSMalQ
# DATA pAfJIusHxR0ylFWkDAMDMzk6x68WinCaWx2hemzNHT17OZUu10sJIEBFXFsavg6wI5T0IiGNUIpjjU7lddYe9I5BCuEkX9rDsGF1
# DATA L5i3S+ZkwoewMZ/i0nNWMMwiaepBgueW48erc4E5kphRUdEUmXI1cuEJ7NjbkjrmuoPpGYKdFiTR6KlrOknIJugCbSg+fO26bqCg
# DATA D91iuKGAyGqQT8gEiCsLdGSMO7xB55FFjEZT5jOljTBlFcI0wYjeXLunUVjIrl1P5uw3ealk4jlbbymNGO2kW8ePEAforaGkjjG4
# DATA oSdCbuY6510qQmUyOFc1TVZwZj77oEdb7nRAqv6F+Q/20NzmXhxtXDWYqroG3LTuC38dUOCW/99Z74Tx/a7VBTDb/+/28u3X77j4
# DATA L8srd77x//s6/r36yuI0GS8e9gaLEDQxOp+cDge3IUpsezQpCzbB6WwhdLQ90HCZHi6pBR0JWJyOVyC707XHJ+hvt6C8Akfn5I0H
# DATA mgzYudITT36nQN6fwm3wpd0APfgYSFUgkWTAy2+2X6DpRbhw5dxdQSiaTpemVJxoOsafOF2/fSjYno+EsM4AyFqV9gBLWjFfptWW
# DATA KlJW4woFLMlboczPUgGvbLGQLfEqAS1IwDL4NXc1xqv6LjzjVRkqoV/1bMmmDprj+40h1iDo3wIjOW2PEY9kReGR4BMTkkQ8gDNR
# DATA Z2yTV1o5ZPuGm24PUOgNZuobK+sND8e17c7Go+C2i+mNS4NTzkWmGylZnRhOg+0WJXvqlU2YDUDiG02mNGHT84xZkXafI0OZVjPU
# DATA atylmsoKxoOt8d9SKOZOGedrrI7DYKpHYmfWYBeaN5iixMmR4TTtfk+ISYneaG7QWcIRlRh4eWWwFHqsYmllOMVLbWephcXMQqir
# DATA lv6jlGVIRjvou87NghwNI4bQ4KWxE2KhnBIbW3sAsmIU8fFwsrBYSrNH9g47xXLiRQ0lOwd/oLea6vYvVcuUw42c1i2naOtWcx0u
# DATA yKmgJ88c0JOLrxf0JIcjIT0r6K6XbGdlJqqSdpUGk+Dq6m1nwDXtd41T9cZSMd16olIVpXALWj9KkDcZUpLmAv7XIClQmD0WMwCM
# DATA 2t6tJQ7jzsbNKQV/x1ao5xzuULMJyd4ioYBPJErFOmXQRIqlWhuHOOKiFj2z2hOdw+g02tcc7CbDbDn4QLT49u721n6rvrUhn7GJ
# DATA 9zH2EzLcX7g9GnCTXp+UjQxEupYRJYj2h6uzwQUn6DDp8nxfgaMC2ryQzDAov2D1k5p5NdpAliEx0RL2/WofjYdJEmGGAhXsrULY
# DATA JkMEPD9C30pM+siV/Rhg+OEn+QrH2hIGgXhOQTCHXRB8yZezQ/jo7bPD3sl0OE04LpejaBP2ZIa3pIbSnAwIkMcfsLzxrMb0SAHv
# DATA 4csxQ/IXjFj8glHP3GuW9g/7h9TUICcG92DlOGN5qJLNRHcqsG4hK4sKPNYbXtKymt2MjXUcRiWwXa/VKJiHuiNh7hOOCfXU33qX
# DATA ieVSyFeqEWBdAJr1OB27K8i61ca0xsiepRJOPfE4ZWKwyhrZpAnvvwVpACy/e7Fbpv2JVgImXQJWFN3URmqNXkdmNG7FzKAHuKA5
# DATA BJtNTDFoSZ3fRTBtVdXwyQANflhlZcyFquRSs9SkRI+nR+NKb7jYH07Aj3pRhwt7cDCWk4sxCUTK0NaMlR13hQDS43uU3alF6lR5
# DATA WXn+VO2xoCZNva5EBL+TVsiz//PFbOqDyvOfn+g2pr+4ema9xDPpftI9Awe10B3WiSAveOADEo9A3hvVAxU4T4Hk0IZvHJa/wEJC
# DATA Czy9QMCumyGoTjsdPBSdXQbEL9WqUJvl8cDeGFQKo5lrfcF/Om1suCpHlNH9ovICJ6gQCDYWYjckukRppGbgboiv7p4UjwqNm8ZL
# DATA TTKE1Sh2/Kg9gixireF0MprKhxPCnaotv7GkmCaPk4YFilA9QUZuUY7xJ/HXulNA04atDWhY5mCK4hHeIhkjEz5OUf5lIJRkMqSv
# DATA CIciwVAQ4uUC7C4MnWJ4m1LiGfT9wl5TekaMdzKAeLrthID7C3bCoxjyu02PTiPjxgAZIV/87PIjwEmKLr988eGLDzCNJGSd/OjF
# DATA zyEpZHT5kUwpGTtQ8+BC/95AsIrouN/GETOC0weYypelDn5ZQj8hMNPH2OzvLz8F+CZqxclE6bcFmULA/WYIsCeDXreDDRrwUNHl
# DATA H8T7f8b8lv8EIOZ+HevtAUOMAoiRlHG4o5129wzNYzE/QDgrE3/qk1CdzCPa7OpkqHrw/c8w9/HPMPPmh4B2JWYmnPBT/BCY6KKz
# DATA sooa0S4LxEgZCon+yZBBFCDIkn5S1+HeQBKRfASExnBcJviWnIBP07r668gkncvnsZskVF4o/DSzheP48n9RCmgxHR9fPpetFZ6p
# DATA LXdRZHL5AyJ8Qcd+gaminwMwfol69XH0zNu+F1V4COO/qERmHmoGtBdU/UtRIbwMyGCQ8fTFh7Yzrt5cglloLoVOIsBwCoTRgyoW
# DATA 0zXLiwXxIWUcZ61QUAgYen0NHtany7UHR6f2jZFnG1a3ANP7HNPGQmrt381GR0shdEuF1nD9ZUZWl2Tcs80dSQ+GQWs4F3YASbFp
# DATA zoIqKnVoMrQRfigULVOdp16zh/9/W3lv/6g40EtNBFOHgrQqRXI4jGZF+77MKpyg3tM5FR1WYlSiiYYU6FoPK447SNON04FAT3I6
# DATA COJyjK6sjbh8zG/Cb8VmU2KFsPWC4pRaZA1kaCxUFvIjMvC2yAtRpcHmXKeh81k01u92RzVC5oaPGsXK3CTa8BDKsgCRdPrbQipQ
# DATA te49bySStThMyaz8obTg6XglP0QLdpi3WVF64rJqxXRJ9ahqSXwujWcGT2HqlJrPXIoLaUE2trREBMMQaPFNIkkpfJTLg2EZVQMj
# DATA TFegngFEGPIhzOdKj4/BNRHPLPYQgRUGscs1Vjhi3ILjm2e5ZjuhN3jXSd2z/yx26m95c9Ihae/WQEKTPALLgomJj1xUk3mxQrkO
# DATA 4DS10fBnQcxbXrFgsat0BMXDB/ZqK7oq8wCAGn9sWkUbnGq+Ka9U1q/o6hcfTnt9EH60u59+e044MFuD5wKCzYZo0w2Tllq26VTc
# DATA t5T2UHNvWFHXOqnCLkO2MVF/4BZ4sWC5b+FCGjyq6HtuIbwl6Kal2RQzD0rLaWU6OcIlP4Ynhfi1d187e62z/9o7rz18be/vybct
# DATA 6PXVqL7BiqY5XLMQ8SGSHmHgkEVRqLjXaB7ZpYJmjwQMI4g1OCelyILWr8pNCFHJZjBnNVKkdrHge4Rg50qqB8WFLEcy6jeRvnQm
# DATA y/emNFfY79I35ndSa2PNlHpqzJbdhpE8z9x8T9pJa0zwnKJCrQKTuJ5GrgR1MW9hqILDZOkWVy636YJWLv9k2sP0uWq+JbN0g5rM
# DATA ejXj0x0IMHYLMVPfHM2aDOZsalTs8VoIo6mwpRyQwdaJwWMCEdM+5UYSCd1/5cbeKRkpDwxcWCnkeruUzf0mviVrDVpVx3nZ7IwJ
# DATA OetjZZrdcdAyU/wiUwjGdqPS1aZZTwL4sCETiOOwKmt1FTFBBt4I1tg0Ywk6YrpH/faRYGIAmBR/61uOt1+usad0zcx/ZYIjB+ac
# DATA dKkKG5nX1VDQVNNVPVrQIDsNrXx1plurMVcOX1GVBDBMvK02Q5L3VFkpcnpAiafFcJ0ktDlTbpP8RU6NNw8wgt6kxZ2WHNxYWpoi
# DATA X3IvhlbWhA905g0NG6LU46CYWrKFcuxG0bvkqYpejfYmw9EIUdJOJBJtQo8q0VokmRcm0uolos+cXRYtS+IuHiForXSnEjP4FE3A
# DATA G/cq3tpSp5XGDeXeTldycvFFylABGOKbgjLKHQogNpkq6lkb9Dp63MAFzj8EzO1uvO77nbZQVwNBP4W7S8VwwHbgVFJDu+K5ZDVx
# DATA rUeRe+TRjD3zw69Ou+0+Rm9nn1LvYDHzCRSZJmF35nwnHhkSuQOgriW+FdOTc9eekFZ/mvkGHbbJ5AN4cenHhndgaAEb60CuOtup
# DATA ly9P/6I0q3ANYt0qguuDkuMLUO6R9utLvmP9AVV7ufJJzlCZxGFb5aHYuu+FlkmufU3szYGcdQzIy1w/ufKkYu+IexspywUf6qQt
# DATA mjNJ/z7zOqlzE7z4BegaI1MzevnZi59Hl7+DOyc+4lwEwRlABUhhJQ/aekB19SFqjT+//BK0laA4/hOojL9EdfnHPIDfzLUyKZqJ
# DATA HOw7fAa3+u1zyOBBypnr16kw57h5U94t9BH9NgeuhIZ0YQs1vuhgar3ws+WXkxInIKtgKFp17NIhm/9I1ai8dtCOc934DzyxyNuf
# DATA FIVwtSwoyK1xgpmDpLNyZW18MgV2toO/FKSRU4y91mqJY6PVKhpvgomx1eZXCrHS8hPMP6hDakAmydGQEwEkQlyRFjPUV0o5grSe
# DATA 3X6HtJwUtkXiE5tl4RtZ/cjGxpovwrpBc5y0syOLjVWAUxmuKPBV5oRByzOKTWifwwQs03Hf1PgFh1dGxQH2MmMSymUMm4Hov/NR
# DATA t6YShqFBsSbfwT/wVqJvlfCtYhgnBSdVc5cmM9M7OC0l0z3C4gBYiJy+xGnuSHf4o2H9tv0mkKLlNSrcR15TQw6npXf5EL5Ky2XJ
# DATA Uvgc50wFSLKxYAn8b42fv4OuuVy96z3iHZyugY4Oyi/QQCXY/lx8NqispgFpbqMKpmqqQTKi3jf0sJpZS8vJF02eZp02Uu1vFqaq
# DATA 6UKHn/kmh58tAwA+UXcJ/KZMAUrJr6mnJXYJmPfForXQ7tFqIQW0WsBUWq044HpK7CbVS1Jl5vhe93x2Xg4wI3Qd9NcxuBnFl/+G
# DATA R/kndHrnNAhZVkiwK78ZBUymrHIukWGUcxRhWm040b988RtoBCojgyoc8n+E2qH9SiQo8Tn3BhIjYdMf4bsfoCUPZTghE6BIV4rE
# DATA ax9QoiXQlf+jkTMce/Yp0C7asrBNQKCF22YNwjPIacAgxXNKiVRY/usI4LrO+C+8qF47/Ht2/Nfy0p3lO27+75WVlde/if/6j43/
# DATA 2tUw75ioozsmBA7S7nvxX8mb4nASzPKwN4FUXNLJgaW9JF8MmI8aL7Mnttg/IYwUf/WIMMy++BcfHzaXGRn7GI7r1Fj8WrelEruV
# DATA DOc9U2oqWV7wLC/3ALCiNzknA27Vgny2Y9wL8cFSXPnxEBzoIXoaLjLvSZ928mg31Yqx4VAk7a7FokY2suLkG9WV1abClT4ajgFB
# DATA VcMAYRC69miltG4GHILCV/WsTUksxU96KROA1MwIw7gGu/X7m3v7u+/GNr6TiexE9Z70h4eF+KbEdrU8k6VHSKDheRo3PAYsQc0O
# DATA HpftQbJJ1OoEFjhP2tz70P769u6Gn5AZasqEolVr5jtikrt8YOkMaNwFNQ54pF1ppJO9eh6Y0KAoa0SE+Ji7Js3skDJMNjQbdNcb
# DATA aTCjOLkCP2k/7paD9lCC64CCALTPWyzYwUeCPUGeoCbauWH7tweE1wVXmYs8Y9QC+0sNNPsqwLkhBr2fIISUgfWKFAyBAFCZIelj
# DATA UTNvkU24ZKewUCzplTCMpUnT+9vbAF/5LhL1nu0WRXXIuF2+jtoYZHiEtjtl9DHXLtbD44h8SEnvf4a2AebeMgxFXPi6T9tHkmJl
# DATA 0jpiww4geNZGUETfcpzLkB2Zz0O8jcMML4y203eJDRZqlA5Qh25+JoR1Wnesy5TkDay0h71kVG/tKK9Z06WgZGy4uHjh8S98ORid
# DATA YSj9e53EsF5YRoUUC4aMfyjaAQoDQckJpd64K8OZA3ns2+VjCBp+trxSurt6EYcdE6GmvCx8fXtrf21zq74LmJ31rf1t+yBRhDyP
# DATA EeUmdIBc+MX0kJ5OX/DFfAyfELabXoDFFI6HwaC94WJmwZB+XMWKzGhinpCSCz8qFuUNZFYW1zLiLVKsHPp0nCNYJhAWA176NKGG
# DATA CkXGERiEqvVRxlLkivEJwgMZVVYgt50gBj8uqaGqa5oxnI7hIKAQkXqQYg6gZ3PeuUf+eUSuZSpgPA6hyQXHyE6MKR7PCyE4G/Qw
# DATA YS8A+MNifnIRBBbUmzag8g9bfsyUKU5scgDH2s+hko3Gw6nxxGGjstAERynRSBtkcLiJ7fBQU6IVg07WNFMp4/BSiaYaML2jTUE6
# DATA YJ4dADJJsoaeKl6jjOsAlzltD5OKzIUaD0wlsA9BiHlZWPJuTwrFLKzEvClTCqGcKWasKc0M+d7DY6/88tLSUrGYDZ+YPUHbPxBH
# DATA SDhXcsj7N0du4mJOkHdidg1bDmxaroYcpisEAnQIu3ClDKpiYWay5Fzq2ZAMs7DwoH5/bZ1kS0pzvvcVn395j0CJocD2DgzURTHV
# DATA AlLgoaRkl9OZXXOcVv5MSIDg6WiEl+UZnUjrKW2F1B7agLUzezpvuGlRYVGcdA1lTWvcFWIf3BWka0RVuiNKp4lsD7yiL91rvADl
# DATA HzYDoiA98N/xHVM2Xoz2AnMynplZbWnXDgMOISNTXY4IZ6XAapnGPMKMlhIFhzdreBkzDMPw1ElLi5YDgcdFZcopSGswHR3kpFIV
# DATA 26FORT9RTqCAOtLyqKLc4+plLyhf8eXkKheT676UuKHwx9pfxxLmjY1CPmumT89mx8CwSgN+CkyRqCoHxoBNzvrbK04vwvA8Whbw
# DATA HXRmdU/tAWq51zHxuPSvxXyR6kEen8/37AoR6SYHdRSTeFjY+zNFxoc5djZlnq7MunF4t405bhr5bxmWn3fDz0cz5+3Dv3nAnBpf
# DATA HX5GeQXoNhEG3L7KVcLwDldaxnFh5uXCuXfmuFq85LXiSleKvNeJnFeJ67tGZF4OruGOMf/9IsXvT5PHQs6bSP5bSAAlxESS0FcO
# DATA zH/h6qa1I5f4UbDSNMEdfN+6nWRdiWOoypwhV15cL4RFSU2v7LJGtSD5rOuKZCrW1g+pJcFVd9+U1rRmKpfc5+CMsHwi/aEw/2iW
# DATA eIHU9HDz/u7a/ub2Vmtv+9Huej22Am2ldxKHH40I4kYzdbG2ujw9ctfL5PYjSLNBsFCW0RJPN6hc69G5pG0W5Icepb9Sy8G1UyYA
# DATA t5NK//Zwc+/h2v76O74FEXTr3L7gy0jcdMBIlytaHUKEzb/67oOSsfTQRs2DZIEW5D0RXe3Y+iLbRh1oS5tmLKwjP6MbvWSmRk8R
# DATA hFZQCsJVyiO00q12w6anGatOystE5zBwx1L1ZBzHApVd58zdAInbyIhc361vxOm4pXkuTS4STp5Z26vvfn9T7cJXUaBIInH+o9mr
# DATA TMhQ0vJFp3kCcXBiCqLD8fBJgsrr0XSSVBY8yaYRiFy6Gdo4TS+dZEjDOjsz9RVM+K5AkHJWSS2MeCBz5jFAc0vI5EAEtCV8pNU0
# DATA EA/joqlHkhPZVmfca/B+wp6yYCW/E2SLuQE4V8CCL6mk4YoYk1xzcsa6rvUAmkdfmubxwH3FtM5ZFLn28N7m/Ufbj/ZoSfbXdu/X
# DATA 9+P5cgQaY9eJApdkILzHu5xcWyg4UBUxhuhVAyF6yhNAW5H4Ed79LpSPzBQEYSEKcHuD6dmhUmegxRr5SMTAaIzBBq2/qWBFJCL4
# DATA qDsGHIUEMYUQcQw3JUaxgcZIma3B4wizbSuRHHvAbefWSvwnUUZYlsDr0EYY28qzKxqNMZPPFRAGM2SCslWErCoBtSdHI6MUrNoh
# DATA 5MscnGjY3h2xfOL+jXsLFhd6xIWgU/wxYehgyzAnGivpAuD9pTudAU4JLZoQoJxdpCkBP3vHx11Uz2zu6NrPIOASwDqjNvazEm3h
# DATA CSHEOaDj9sBwV4QcoV2AKwwyCUeGdPa31r5423smKp6hgUhvYJb6QAqk1u2CuQifkY7QYfyIHp41VdIXHXQxs4fGq6k8jCt4pnwe
# DATA WSegHB6dzadr9UKdMOmdH3iWds2fCUildACztR4X1yNAvxrtCz6pFgQ2GDn5SL4qlw/Oq8ddZL3j5LQ3AsTaAcEdyYtWh/EnPctS
# DATA 6LQwZzV4ZugCoZMjJ9aXbzwIZHiHOIo2xPO2JkOkFoMUcpoJ9Ka4AtLoQgqOp7L9sLGn4lp/VPL3cEr6tIT2NfLTMp4Mx46tUvXl
# DATA lTntS25VjpytEcHTQUZTPAuLxSxeFxREmWFK6i5CduEreNcR5QUg92cB4/NDG2bHz2xmZpUgCqbHZnQoPSrQH8qOSr0ycyXbMUl5
# DATA /IkBsgf5NOSNIm9f0zfxJcQ9PQop5klHOMN11zyjpCTir2VWmL17j3PRXxhoklrJ2LY5rSAvZWrjRq8Q5U8gM2wBp6uU6dTpWoak
# DATA h7l/uPqXHu+S7qUpldIsPPe2kB9mTn61huurcelK6QO9EmpYi2HSOaKEJtmAL++sI196iRrOZp5xQ0MxWMRqo8RwPUHsGUPC9V5C
# DATA 1Zrh5JmOrICpdXVBfgweIjLzsT16PnOCPZp98sz0J8nlRaJHWVIdiqeD9uN2r98+JJCVOE0ffS3XyXQ1NfULkydSB2MOzhaPDofD
# DATA vumfrq4kGfVR9HKVxtmoigte0/Ffx1p1N/VPWdVq/59Usr8IgKSqW3S7c86QMApkeUVimgBYA+fcxSPibCj43XDQO8Ks3FyeILtO
# DATA AdDSK/QdVUUIRCu8XebeKrafv307dDz7d7to4NW/+xumqKWNsS4NhGQjV3jvZ+xMqM1BKwlC46cMyarH74e97zO6YSN3ZLFjjQUq
# DATA oTAy1atrG+8qHyE+VS0Ftgon1zprHWGuhTvEOTDhtbvGI8nN+kNxnc6vr97eqZM1xFZb59Oza7QHq8eytyk9ooDlLMkEUB9s4cSR
# DATA SJp2gxiET+1JZAhsFCsQhz2KN8tLSwpx4mjYH44D1Zp2YoPksvqqesFgFQrdItBHuWBS51P0RS1/Nl+p8YqbgpbkSpKqVNCFeUob
# DATA qr6JuLGQpg80eHJ1FbgpGm0nEIoC6Iq9iSjH6kCAogITYncEGh/MXCqVfbPkg79YDFgb+lVjmIZQXU2jSuDKJQvPtLOwmQO0BXub
# DATA W/clfCtq7pW+zyRFVndtYxwjWK467T4YiVj8BNMgIkriOnFYS1KJpFZ3ctqeGHoFWHquEWNGgQpIJXECqjDUM0yeDMuSIHRGR2lr
# DATA actkOEgSFca17HTOEao5VVcAd6V1WYxEFdGrFkGc1QAEU/wWS3mVVsAaEoWyqUu5HVxoiAB03HRVhvsE+fkzz7LNLdquMujeJHsZ
# DATA CCe0ftOqANo2jthkXqnFfqKNVnMvoeJqGD07GNBuxuy8PCfefbJ6e2l56WBwYWYdPxuKSyklV6LBNnhYTerKY0H+Z9bc4YYExT0n
# DATA KDJ9ZUuYrY9deakCQG7hExF0rHFqAiIuzyA0+AaBAvKE2bUiuXO9i93J0SKWW9QEQio6IAcaYtFMEaOoRn8G1xUalr2EGv4Yg4kF
# DATA 76rJNMDQuFwXzW5VjXLJr4XINCXwTpfCORfQyDdgx2jrlHKSMcj2yG+ZyKwLNSQtSnd+UXSyZPGb1mUGcyO1z6Q3lMm4Atm7UzjY
# DATA O2t7rY36Tn1ro761L/mZ1ObkgIxOy1BPuemNqMFyGO04nKV+DqxidVedA4bYhRtu6ihVXC69VFVD+1vnYxRyhE3bfUbHouMcsCEF
# DATA 9x6KO6e4wL3JHkvylIzEDJn+6q/aGTwiliCiM8hURsqVBK4BgpG3B5ExiXgOa6Wx4hPQ6ybeAI+V01TDyENkrgPMOlTTTK1GCjRQ
# DATA SzwYxvMjLGtYn+zX8pefDcec+qYNyGxDrtG5mxqSm08NeIXYXnL4b/db1AE3ItfoVpEsOOq78lB08iipGlWgfUqIrw7vzapO31ef
# DATA AVVUzdhc3mc6KBdKXBRD++eC/cEANbRjwVr/x0PcppJIbshbzY4xl6ADdVIw0IvCoF4OLm7K7sggZYmbi0lDY5XBu9tiRy0XuU+t
# DATA g4rVIM+vTnvS9Ygw2J2QP5nJdzXgIdfqGeO8RQ9qsf3p5/vxTe8onLMeSl+F1wcMGfcr5JM7B8Wb6dYC1F/MZXjcrT/cFnd31Cqs
# DATA b2+9vbn7sO6Ab9ibu+q4jtN+t89o+w1HCXocloNC3uGYrdJDymhaW1nJr9K2yWkuMyEo3B6pl1H8loZw+ZRzZ550U/pIxvWcTRmd
# DATA 06yhmA4AapSXLKeYmVjFmT7PnzllawRjZVXWWEtoAdBI5z4VC7l43FYPiqlxtVxjgJT8vkP2WpAlkLBNCjd+BoOQL+Q2g7MOeo8s
# DATA YvYPcn1UsddpGlaqcUaWDK5kAlcQWIpC0EQttzwHpL6Y1fsBXFUI2iEGGubms/BWg3vZZCHzTMWM/e3KF3O0Ys2jU48LEJwimgSa
# DATA MEpNB3TR9mI36DJjoxdwIJFn8ApGUmWOkkfK+SbQ6uDYqNN9rsKRGDMVW/ND42aGZJiwudmQuTCTLkyuGUqgqV5ZRECX2MnpdCqP
# DATA foNTVr20X4oxVuXbNjRSGhiHlohzSuO215QrlysSfUkEMNPn3xfVi3Y7rGgy8eSl17usxogDCCHsKMgrq4yptNDyuukaStmizKjj
# DATA tLUsMafWCuWddpKw46gkCAYLxAvPkfgOMy2+oz4H8QSPpHEgEcugs2krdXKGf7IXU+t55OTyyyjOu7Cua7bMtsU2Vyu4I9+ukPHf
# DATA kenKLLoN0d+xGwpCjmODx5pOrCOGf7HmAZ5RRBjEXyW9n3ajv43u3rlz++483uj1re8bspB2SgVPjh4oovuFcfyjQBh4rWCEBpSb
# DATA tw4q2d+L36KMJln6OoglqTz0EJOUw2bNctg0l8lx0LQPL8qYRnQt84GtP9rbb+09ure3vru5gyFCu/VHe3UeG6hDqGrBOA4GyqL3
# DATA cuEwZPd0QmDMeHaOS7Jkdrt4UUvF8pGf3vk/rZkmh2qRljGciy5oV8mysTPEhAbSNC8wmRNt7U60VBgmejdgvChjuOhCokPt2NvX
# DATA 9fmj4NeXi6LOd8tMCZBLmRsfkYM705AdaTa4A00HgtLeCVYYVE4kjRkjEXfkrfo6b+T/+mhz170tp/XBcz6ApenkAeuw9f1zZy2k
# DATA 14I5CzMFPi353XwmrlpV1We8eAUSadk3xhT0kGAOl4uLjJxqqYsKyZxzbBzPeUxOlhA4uuNJi3ltixlr4kcmE7sovUSyQdeakz7x
# DATA nnnAZTYX/sv+kdBgAmoauXiUh4DrTCbn4xFNxPepNiT6ADa8n7Q68B5vlo3tH2yJjb9Rb917sL3+vfqGmC1x0oGwjrWC/zyYjvHL
# DATA gkvnodye+ve07J4pFOPThU6rJw93971A0cwUfnQM6sJ8EBTTM8TN5QmI0pi5m2mCiiV3KKqbRoo5PmCvkjMwrfZQ5ki62fKg0H6a
# DATA L9FUHnveX5ANL3t359jEX4VV6+pWqrntYVlWra8oK+GrcBZTxtOkK1ZRfOifv4mXPiOcSEbDJF2Iz6Zfh/0+tBeRQ0Fl4T+9zSdk
# DATA 0bo+W+L1WwevaJ28Hluidfxfu+3LP3pv3iw8i11TmETKnnU6Icv0hRp95QLnjFkWtfzZKq9ue7uCXSHTUvaV5/EKOkXOSjxpOkXO
# DATA Z7+a3y72Muaa3EYLP6tehvrdD6nwDQiWvcz+LcsAx5UrwxrWk//1NGPhXBOeYmI04ORfwnh2NTOSzBTIrTgZlzPz7l2HfeiqOfm+
# DATA sS1l2Ja+7oSFqYzOzFdIdDUd2xpGR9DXsX8pKJ5UKhW/h8MvpHeIq6UsuM0Vdfyh4XYesh34NxIEg1A6UnKJrZFTyvDpeS2WwCbx
# DATA bOSSnHAljEsRwqRYuK47Y66p55BIy5Bhw8jkiDoGRmzPQ6U9ODodjmc7cW5s7tbXAcECfUjqD3f239VxlD0JDzCHLcOyyiipTkJK
# DATA GIMRIj8CxBUNUFZs5yX6jLYScNpVMTKKdJQPbr5QmN3tHxqVEkka4e0yVjkcOGz3paa92uVI3frSBrr9cG3TU1Wi3To/gitp0nv9
# DATA Cd2T+hA7XRMVVBhPWl48eRXRqiFXVMb5okXNWCIGHvVvYeRnjt3pJ9fdi8yVk+gLYuX+TlBHq/7Dzb39vdjbiqS6YVaTrnoh9mfp
# DATA XXrH1vB9Kjc9ftd0TM24yzwxao+PTnuPu3yz5brQ7TYaDo66b8oE9IY67dVoOkDghK5usQdZY9oDjsPogjGFEsccjmHbaydfbi9N
# DATA JaM6NqeLtVF1Lh2NxxayQRKcJ8D2TOiIQDVXRdZykSrwnJCTtiiv8FPLGUyXzx56ieC4WsP3jJnQLx+dihcL+F4xAwPcSuUmivDR
# DATA ofX3AUV97XQyGVUXNdB79fYShbqFCsMyy21QGWuY4JAOybdQl8x+W4A0z+z4XSM6sQqeVYLmkzL4ZY66FJwpxFRUn1SjhuUOopoq
# DATA Oor3eIS4QKL8cby88nplSfzfcvUZPL3AEBlXU09MB9545oBFkLhVHg/7ae4lbk3DkxMKbH4Wd8Y9TEdMRsqy1AENR1J/+Cw+az8t
# DATA g+kdCi0vnZEO8mmZxxvfji/cBijm9Oi0e/Qe1jARcwdDjdcfbqB0KagOeSr+97gLSAo3eN31ZMAsLKKxVcjKi1TnjWJFcJ9BYVz7
# DATA WxlujilRx5Xhe28tVZeLxcoRAjMUik4J8RMjJ4gKhUQDXb+DTJ4Dm/UDwduAS4kHyysUjDqetEbdcW8InnTxylISX1ykHa4w4w25
# DATA WOIaNxPYA6529NG2UD+TQe6eExEti7/OFB2vu8bHgds3fiyDJRiCQaXOttQmZH+23nim3hC9uFBvQZcgew4slvY35CFwBbprrmyR
# DATA pqy1NpKOq5Ji9tXizoreAA0Du4w8s5gAPayuVJaXK98WIsqoN+jGOZiCMnjC7Nzf3qjfe3QfCp+J6evBvW1yNKotxTiLkh/EbyxV
# DATA 30CGt7p6uyr+Z3xcnHZGSMUyIi7Eb/Q0oU9YNRSZVh0PlUxZhjDY6iL8Vz+jmakush7Y8l6nOZNdoJnSNUmyMOvBZxezeDIJU2Up
# DATA TInLgqve/2rc7xzuZfsXVxFMpeBTimPCdqMA/HUJDK9oQVbQh4uXgOlJ9Qg0NWqZytBUvX8ODWpntkZBXs5s3WZQEZXbJnbhRjYR
# DATA sqgNKcdoz5i8vMon/ThBUCGZ1LeyNj6Zwm7dwV8KEvoOFAatlli9VqtovFkR9N1q8yuFWEW4A80S6nKtESt9elnDQBNIC7r3xwTl
# DATA M+FLD2sytP1lOu4qvlyejvv8C98GygBMjicYiFXq7Fb+lHhVEfTC8BF4kyxz0Coyr2nSLQPf0d+oJpKNXMwDeRSGMBuaGTNTLgP5
# DATA itIQhVvbQRWYdIAxpEvTyd52IIpRokfkwNSEu9YU2fOhRyzH2juz05BSVU+xTraq0ODIgGKCPYQHCGKodj0WvyRo0sey+AdKJxpx
# DATA Cr5VbDCFIKW4KBPotdaZno2SQhBgHOslDQd+NPDM8bvJJ7uDRJBXq50c9XoMMc2yfD+rh93YUvyi0R0Lk5JNrAC6gunn5JiLwdPX
# DATA 4OUk76WmEasWOT0o2dou8MVEzZXbn6JaC/WqY8HTUy+B4mdNMd8X8LOy0NFLqU6TgUHNWAvc1hnUIQHAVG+vsuAuz8hozwVvdmfJ
# DATA 0LfRfLNy5Aq9MthWRocMvGC3L/Dw6g1rDmkCmIQ90HPOAn8zCDOzH5K7u6OXuuv5WjU2DSph3a4YvsxKlWVMJGg8YryvBuifhXQo
# DATA EuvGCefAUItnD1ceikbmZFb4ewuLTpudvBsxu1l9AFcd0RdMF9lNz8+IZnXFOvE9EH3lDJ3SrWL6PiH3SkptDzFtlh9l8LAtXlxh
# DATA 7+jj2QdO8uwS/ijUdEoTRWOpmd2gIQKk3S0Ncpd+89exWlr8coeqUY3S1knWbFrKJcJWNslpzC0h6oqOtdBs1Gphl1ot2IetFvcI
# DATA 1jjpnQymCKxYgI/tfmVv8/5+ffdhKdLf33m0Yyaap+f0p0AVlCJOxXKzJW5i51rX4vu/kOy9cGXnTxIX9s4TQat1aEW7coKGZfi4
# DATA Oxp3j3tPM/w/baheK02vAjXMlRgz0D1xFU4wI7qL9pwu1YgeXf5zdPnnFz+7/OTy95dfiP/+MXrxwYsPxYPn4uunL/7H5ScRPH/x
# DATA oSh2+eXlx5efXX7+4tcv/lEUhd9/E11+Br88x5c/v/y0El3+v6LMc1Hdpy8+hLefX34M9b/4wCoXwf9Dw59efnT5XJT84sUvofH/
# DATA Lor88fLzaG1nsyyefinqgpaevwn9+vmLf4KKxPOPxOdfi2/PRQ+cDj/HDov6L/9w+Sd8GSuouLds0uGura/X9/Zab69tPuAJ+TdR
# DATA 15eiU5+Iv59BbbnGzY3+GV/+oyhPjUZmdS9+hTPyzv7+zl5Zz0spEsW/xFH8XFT5BX/+lXhOr30gGvx1ePaew+xF5kQ50/Hil3IA
# DATA fxZfPxClYIn+RUwcFYPOfqa6b83Zi196c4Yu6623xVy1HkJszz0wGG1+f22/jlP3/6UsHg5Q9Pv38FUu+xcwA+IhUN5zGC9ZWXBw
# DATA 0Al8ZAxy6e7Skuj6/yOrlTOO35+LjosRex2WBkndceyoQ6JfXv72xS/F2hINzkOWEXYPJw0n80/cq9/ieD8RH5fvRt/r3UvtmI4P
# DATA CPQrbev8Vnz4A/Tz56LcpyX8FZv/HAjzU/n9OU8jEmA1Av12Ul1kn8Pu0/bZqI/egF7nkEK5axaz+L+oBdErQaq/A+Kxe4aNfSJm
# DATA 8+fY8AeiMNYl1o1f/ZyX6/MXvwJKdytAGv0zjuRXl38Q1fwRZ6I9nQzNXl6kM2XJBtGFSnNoIT9c/quoGZbpueASn3qMI7BTeDH/
# DATA gBQIO/EXGdtafPyf0eXvxZr8DGn7c1yJz0SpLwT5fHr5O/yF2v41sDNR12e4vJLKBFf7pahSdAF+Fb8JovywAofG33zz7y/v36Qv
# DATA ZKDzr7aNJfHv7uoq/hX/nL8rK6vLd+Uzfv768srdv4mWvo4JmILqTTT5f+j637hxY707nlAodjdiJyWQwjmvrDZ+k26x+yTalZY4
# DATA 6ehFYRIYtN07w/us1AbL71QR6fLkM7g/yc/DZAHjiMCa0+8dRvwYLheyyFhVpkVK9eRcfRQsdAT3iwWqkKVjWSHdpUuWYatFD5NS
# DATA hDcaVnKLq8AgSfqFm3AxKCHIKYflHrd7fbi3MZOuxUIS+QR4pOB1P0N+KHnhTl1cBIDzCp776Yv/ztwWWDXzSpbHQFjAg+NLKChO
# DATA RhLZLBnuU2S2ookPoSpR6jM82p/HLjK9IXCLwRcaMY8E/BBhLJDIEVKj1WBI4rLWHk1gNMPpBB6SxVGhWt8x3F4QR5zsAkfDTlYW
# DATA OWeGAkjaFcK4ks6MmgJbo3ZvXDgdJhOG89A/lSh5kLl0SS1W/oDkfSXfZHuLeBt803qPKUIIL6tGlUVW14iKDcR8vM9Zr9ox9uDE
# DATA doR4ieJkHlHUJH6PDwYH44OleKaKli4sKPgAkfARLeVLIVJEKMyB8AjiNIuPQvbA+8KnL/4BiAEEzI/wFUElfp7pkYEkAaPyIQCW
# DATA l1ZWo5v4Z2aH/92nPRYNmIJV50EEkZ0XYytLsRMluU9N0VLIHL8A4TJ62LunUv3tdtsd9ISKkqHLjmDpuz+ZgnsMOIeDC+00Ycxa
# DATA iWIMtg+goYoigBYRulhj/ARenOIpqSYOz0HhX1QLbT2lYBbmA/HTO0vfRmPcYAh+DvAJfTO6AzSpvHF3FR1skFGoZuWotkUte3sP
# DATA ZLRJEnUwYxVimvYSxCQAX6EJ4+a/KbYJqInEQg5+2h0PZVYDCi7h8rRjVcKqw7gz7CaEb2Bum1g6Qs4cCewd8U1vPnssOYONTVQe
# DATA j1MGyQgkxo+BLQIVObL572AvAG3Rje55tuvmddSv+ADMA+7ywFlRsLiQnjO0hVi/yaBd295znWv18us0x1rZd2C4B4GET/dMuOp+
# DATA BKeUMaOCG4gnz/EK9Ny7m+TglF9LLzihFMkSSZ9IAMQHMAha8gN/pyPyp9LA9WoE6yRhGJLocDg5jXb31nDD1tc39tbeFAcUp8g5
# DATA AxdB/PVs2Jn2e4iZY7Cr0fSw3zsCRGOPCMRPgo1Z9BDiN8zMAjWN5OviJ0lPozakOiHzb5JUZZ2SX2qHY6Nzr9ScRjJ35b95ugh9
# DATA bsBxIJbhSyH7fIjCzodSN4YKu5DQ8+Ln0g8TzLXBidK7BS3rHfIScOaq0umCIFPwUhmJuipYDBa5NRm2ElFw0EkK2KBMDlaj5GDL
# DATA TUg9KQmjMhg+KUjaqEwnR8UKfBO9OBsVZvAulPc+i1Dv9keaBb7ihwQ/uKv/E9zWvyD15vMX/4gqiQ9e/MbOghQ4A1UQyeh8tsBl
# DATA WL7SZC99rF5NjOPl7IIpS2KIOEEdizHUkSg8JKNwbgSny/9FU4ci0++wU4kjeyFHUbKXIWQpVY+Y4A8EDX+OWpE/xl7XAz7BIS9g
# DATA 4wXPDxjmDOi6EEOOrKNTceJURt0zsh/1HkPCTvjKAkq/o/NRme4fWIthPaE8lLLVRfjZgj2ZK0/x5f+Pyq5P8HD9xBL0QAC05VlT
# DATA JHTnVLz+J7zcqFlFOdGQZ8UAJUL6yJLPqNd+1HDAbGLjA4IAKSbop2LP4yQRZ3DG3J4Mz3pH3JY7caoeyxbC5o/8zYqhuWGnWatk
# DATA IBZiXUlK1NxIBrJxFiub9NJDSb1hj5xxulFodmH0SZLlZTIkmfiUUAUhKRJf0MU+AX3nCPZ4DaPvyHUeYYiPe09rcWXST8pxYDUR
# DATA LnmYVI47wPkLZiPxk8MYDUuCpXfbZ27WLHjGhktvYEaJ4/40OXXCAKG95HxwVJBlxBgGw4IRzT1MlE8+LToGudO+hEjFvjEE5G4o
# DATA MaauFfNoBZuXFM66k9Nhp8Q4CA4Cn5minApY0WUyE7lxI4Qn/qXw7u03VgM/Az+L/ku0NFx6/fUsHruxtWf2uSp4gTjKf6+MHcbV
# DATA D7jp5tamYhwR2gikrQTZwl1xp3Iwx0xVUoWQVtjVUEOKSQw181ViHXDSD04KcaMzSJoHg/gWDtPwzpDr1e1jRmpIgqHcVsU7ykev
# DATA Oz7rTSj0vvAMfmkd9YfTznG/DSb9UY+s3jECBtC6kReCKsQJf+jdk6MhvcZvqaVLeVWmgKB+UsIJtxPdM05yFOgciIFGIgpzNEa1
# DATA Sh4yWgLJT5U2km0/RncUMaPA4vjLmL+o/B1USQUTTszKL3H5z0AcynBLVCSOixf/QAL852joxfPnt2wA+YIvdIIGy0p99pwsmVAk
# DATA dpDhTLg/OVaG58ktUvwLkvQnl38QjYHF6gNtgPs5HnjGZrDaZ3Z3lRAii+1SbRCiW/nxsDcoHMfP3rsA+/lj8NInV5SSNf0yu0cF
# DATA YRUx9y7zGnA2N6Q2pKBSJNlODkEwpISzqRisYLbzI7ZiBIAaiUHHsQENWbl1UG7e+q5+UjHBI5vPVkqQOBRrmy2+pKlsadNonn4q
# DATA OAP6N8ccIEG9jW/h31sxxkIg1cuBmGlicbX7iUYHtc9cXblXXH5cfNweL/Z7hzoV8KJ4vGjJhWmFDFlR5glSXJSaviVX6hYGgMS3
# DATA xGu3Yj8OxA4jM/IOudoOY2yi5oTU0fm1J46PWHSrhizlFnAxom6stpi3u+WZiZMMJybzrmEGyUi3eNojcJsby1Q/YiNg7TpFX4CE
# DATA dR6V9tFZt9wg4m02FOIpQAVxhbN5jUO0guugy8Of4J74ITK7P1nMjvtEYgF11o8v1xptLJGp0Z5jMykeiNbnj/GK+mm0tv6wrtS9
# DATA CRq9xWE26h6JC6JYRNKZPO0e7WFSm59Mh+DfGIHOpIO+jkcT0s0kp91+X/5O+hMhCLZHdIrhQHSM5MEB0NCB+BcbkZM36OEN89lr
# DATA 8Oy117iHBn1QciruMP+Ni4uSFm7FMojQTpAaNx4NehMha2wYkRC7XduQtv9gz7wjHwzWjoUsU+OIr/IQRMQue9hFHC7NrR0MftCG
# DATA 0yJYFnmT1RkOyRH92YdAAiEkJadDUe7Rw3byXm1JSHcHAzX7tRuC0dGc3opvHICSiA+qu6urV5gg3Dy5pkdOjDEpYl+JSWv3YUyN
# DATA fahJvLU9WG8LObzTHtdulsX/RUu3S8t3qktLVeBT1tB3BWGJc/On3c5Gt98+3+se1W7fhVI7oJRP4DJQm4gzFuvfJMtmk2a327l3
# DATA XsPOJ2pinbkIhMZcKSomV0CMxJKgSJYRqvRMOUMBHWD8BeCbkHpvcqpiNcdSkjV8VRtGKIeplRZfWW9o+bLSqY6BLJTpzQoTSRgq
# DATA UEWNwUcctJnrYuRHgdxS1jj/RynTcvBkTWZW9ktanH86xklx3wKl1SgcWuK4o6oJN9yYXW1XuyKty+2Kpe9qV1Dj1bYjuaFPpg+s
# DATA 5648OrecpqWqbnYzpqv6fG0aJGQ0bdxA2xUpDIqa+RbarpgidLhiJzyVBE1zJCxqmvVfeRhE3lUrMS/Mmzq0xUc6CUOOwgwmaUBb
# DATA k4tzhWAV/btiCsnwvrMl0Vej73W7I7RUSvyiSB7FeOOGnN6Do/4U0M4j8Mw4HE7iJOoDGgFfSJKKnyW9EU/6MoiUt2XVmExrN1Ow
# DATA Jw/KNIZXtFBQ5C1vlYV9aZax02XSQcDTZIFQhpVNJOgaSZgn/SSQz53lF/BTIsA2YyQou1i/Qp9DGE9BmYXMC1+++Ae6Pr74n+SY
# DATA gRdMNM7DBVOczE4KIHJDF002rM40i2+aP0FPmjncyGd4d4fdq+Ho9jytLcXIlbyvwfr+YwIswQSurCIjkUy8/LgH1xWDH+iUgxKB
# DATA pBv1hycVx2U/vvxXw7FFzGhVXKAMv0aE5NO5R7vUdz1y1u3GpksMOyyii83m1mZJO1SI/2dzO0TswkBqRiq1dKfL5f8TXRSnx09a
# DATA J9P2uPMVegFm+/8tr9y5u2L7/y0v3V5e+sb/72vy/9vvgm27Pe71AfAhAUML5A1lHKJHb/9ASLGYTZePoxLp33sDSjoLlogxJZg+
# DATA z3IBPD4aTPpz+Pslp9NJT71A8TLzeQDyd8AukgoudNihCK8ZfnPk9hf2jhOHv+Mot3on2+uiO3hce3bz5jCRSQLE+fpgvbX2AF3m
# DATA 1w2F70w/u13yaDTOMfAR+5ismi8+gNu2joD4VNrcMBxD/Pc38FC8Ipb1zSjAT4+F0PUEcKouPwIfGYwn+PmLX8czffjEnLWM41Dm
# DATA A5EQhKc9NFMak7yDthsLXctG+mXrNbxZedIWDFpO9p3VpTyAmvTmBJTVA+hRMT2hQKCR5SUPZt/o/D6Vqj8d2Wh1urL3ev2+CySp
# DATA W8kyp9mGNLplagWTtOOkaqd9+sjWT4MpFq2vH6IOHcjhcxUgJMhEW7hfwpInjpmgJQ+MamT+NuvHEeez9v11GfvG3cPhcNKS7LQg
# DATA pq3EKrKjibgeiU0mJJphX0gyNVa5eKrfMsy1rAEkoOmgN6mlKmi8FxEfVquyNOVRu9dCe59Zfhg5KZDbz+VecdYev4eadXqJUF8I
# DATA LCNmzeM+ouWJ6S6jg9ePh4dig4tBAzbfaPhEvNQfJglMX7/3XlcqKsVdbDJuD5IeHHt4sXQ1j2IWX17tyJwAlq6UpiLDhcJN6Jze
# DATA ohti1qQOEfqjVIWmQiyCPBWdHmVlnZzW0Y+iJtN70AwWKa3VwSBVb2jXaGoOAVSOZ0VUciPinLniLGwf9ruGlnFnmExqi9NkvHjY
# DATA GyyOz6LyceR1w2omTUWHiFDlKVyADDWdoa1Ej3hjQ8WUQl2QPVz1pUrMK0VdjmkvVTDPubVO1EtIG4FCk2xV+vPwUUZBvlUmzhms
# DATA AIXybkcekKWIgpZF1zgMoSumT9zD+duT097RaY1kpgp+KUmpzEwcJl4nZEHMPkXSEB+lWJv4UX4CEEb7TCec4OMnohC2UIjFF9vM
# DATA IB54JzhXaB/17NBco7lGPieRcpq+Px7+UEFXvgSOA0pEMk0grzhNuWWhyGiX+5lRY6C+EG/795BIxY5PX3I08sfsIyV42ptSejbC
# DATA 8f5MscCXX/AcSluIml5+UBZzZBURROkWEo/slZCVsYZElZoxLI5wdLi2dJT+CIdFoqV6CI6bbmAxzYVy/PAH0ukl7fFZC/gveFAw
# DATA qSLR2WdgMXQIMmS12IwRatoCR18Qu5RZ/5rgMbJ+mUoOZAvQuYEKQwrBlWgtAjlOcDCJkjoG1FX04wVVRT/qsQO+wTI6LuTt0bDf
# DATA Z4ClchlPY+wb8fZyWbAforka4kJqRid+wxMG0oqMBPWc19aOjqbj9hHaLpZBW0YbR2cjl5yqWQymzpA7zXgBFsJ4Y9b+8WQbQ6OJ
# DATA nRX3vjMxX09OuwMGm+fgsXavb2guw52xe2+aVDO4RM5dnEbyetuiWzh7If9MbN5PIfz1I5u2Lz95MyL/JPRp/qO0wKaKMMgP+Af5
# DATA 8EuoAsyk4BSNHpAWGK3aGYWiPV/mkcTYYbgHAKFO2XS+coy2nEhkwXeZlmK4Q4gLdk31aLcOMNcb9d1c4F9cDQ0pqfDXxnK1qbCo
# DATA 5LPqchPUroCyHzdJj2j+brJMWSuzTAoW42qWmo7ZfJboq53enl/+Fh3cgYp8y/hnSstf9Nz44kWx7I6ADj4Elf7w6D3vXgaO8Ahh
# DATA MuAbpPi23Vrfra/tR+/Tl92NH+zKz1vbb28/eLD9A0tSIfR+ITaOpyOAwpH4JMdjuL04jq2Ile+An2xu7ZvYJ9lYKD4eikwDoN9o
# DATA bd7fcpW23+ueHw6FeLQpe1ooZkOyzNWrMEKLMSts+J59LYVlMuYMFGDitikeFuA/JX4CwCqt+g8zNNOeLKgByV7ewuBNZgZYTKyE
# DATA GBRwxP8wnPXNdP73JaIhvPgHjLghXhnWRsW22cPcTobhYz57RgbYTdjkYLaqjA6m7QKDef8J1Wq/TNWhBQYoJYr4L83GQIlqyu0T
# DATA cEX8ikwAmfr/5aU7d1dvu/r/15e+if//Wv69+oq6eEMG8tH55HQ4uL1w48aNB5y6HTIBEZVIJ7UK7BNO9U5p3DHDAcLBQV6D8XB6
# DATA cooSoZKacxsGTtsJGATU17P2EVkKAPgF9Rhw5NCPoPcFZJZdiAlOJu8I1ti/DngBIUKqz+BqNaFm040PwDMsawM2Nh33RVuVMfVO
# DATA tsmdLcHPcHAsqA4Q7zFa0Q4PiE0c/IUxzxcoOzka1Nle30JXfyHJGTkSFtYfbMKNCde8DwtMKhcpYcQL69tb+0IQq+8C1tb+7vYD
# DATA LG6LIaBMHQ/78cJefff7m+t1+w7GIHVIMUqNuPBoa3O/tbu9va9lm5Cz2MLOo11I4QGJSFPqLD9eFi3vr92v72GIFGoxOLtLZ/hk
# DATA gIocjJSiJJMMQ0tZL2JO7XnOL4AzR28glpJBa3vH8pcjQc4D8UJx4eHaD1sPtu+37r27j00aYfNKbUsppMbDEzHXCWfHGcuVFgQF
# DATA GIqIZl+Kuo91eIzYFTsQPpmcRodgYhP7SMzDiMokJc7uIeVSKUYneE1uP4mYDGUkOOwxur8RxdVAqdnqQcZHfMDKKLpy2wk2rDyq
# DATA 6OEC20chZvOKL7LaxEgnyNoZduEQ7cks5rITUv+gC6UpbIz6TroyEJoXWtSCc6KT+nAOLVp1wpGHK2a342tuHiHd+Nl97u/W9/Zs
# DATA sdsZMOVIkeuKKgU5Lifn5mAIajGMAIX/FAL3b1mNNcPaasCSDyCfbw0nbwM5ONFkRgXPYpwl9M+hzBr4F9Wp3c4aYHyLHsGNGikJ
# DATA kNQRJJ2hXBIDSl7sk8e9IeriZAMNrr2p0AvgJcEsxJbqYhoa4EGCUBOpDQHgQPJqEgQL5kPtCwUb74mQLxOFVEBrWgED8tMCtgQR
# DATA tNZT2amiP/qGMYpmQxYE16ez9tPCUgmXouyORc9Ms+hVWSHOQn2p8Yzar9VErfQibmNcQ3BKgxCFg6dLS+WDp8vHB09fPxYfvn3c
# DATA 5JRpWLYo7qArS80FexC8MNDvQuDprajxLG7rdcSaAEafmAgVFN/x70Wz2CivrFbdNjgL4RplmRcVLYQy92FOQ34n5NNKtbjcjfy7
# DATA qg7D8XmB7RiP5TxNbTjVa3C/zN6gDs8zNqp9w1B3CtPDSnpTFdP7GN7pSLbiuUPFzn5S2otRv8vRVnrCRqcIk87en1wk5gmGU54S
# DATA dKuO2KzX56qelRuyDYBveCaL50NWDE00l7iZY1FHILcfHNJcpbUpXf89wGolpi44t34bb+vyMc1bA+et2gymadRTgO4oBd7uyfSs
# DATA oCptYIXNzLoFcyjM5BFFP9UoOmeoTtSipWrQ5cNdK84E1keTIlhelM9cp5eM+u3zqI0RdW3IzRDdWIoYbOBGxfU/yCZZwyvQS2Ur
# DATA RFWDlPXh4RGoPEg2Ya4gbxOS9a1oWf6wLqYe+E6/OyjQvIYyeCDp7k0wo4ZVlhPXMfnjBRubcNM6dcdHxN+Wl5YC7xABUOduYplF
# DATA sxW3S4lxLBpbRj+m9BuSWVbDLNSptNtvjxJIcYKrJV6yqLJgtHMsyCE5pYZIHnoCRBjsCR5fRW8EEBF+Bh3ZldRltCsfmce9f6Rc
# DATA CHZ+1BekYMlDhpOlVBYLYiHGLxE++sMTZvrs6cBnLuRMhVRFgYyckqtgygs/J2Te6MrNATreKwQvUZ2uJUcytvnSr7EMaKabUeH3
# DATA x52wevUHu9tbD96VOlVL2Vr/4fqDTGWrh1CgRDHgk36WzKrLWFV5CMqFzsMtwYo+c5dKL16F4Ipk2KV6bCUYJb9f/QsFjwcAB2QZ
# DATA K4FuGiqCmJGjPqQwPu64flAGl9Kq1eMOx/X7dNlC6i7QBYjvVhDnMdFBoHw5ImmnEDdARqC8epPxMZ7g8Wvvll87K7/W2X/tnepr
# DATA D6uv7f19TK59lZMzOuNRjGiiVwLdQyBlFnyjpshLIlYRtfF0clx+A6JRYeRJLWY3DymDcJ+k55E/LEZjYkrrGvvTJppcVLm2s1Pf
# DATA 2nBJMdXBSk03aFSpp1XXAT5l/mOGoCbbkMQVV8ppyKOlPDvox2LemsUNHMIkAXEPrkzZFGYwMco7J9GtPFYmt0XqFOPkpHJCZoBf
# DATA 70zxBoGfLD7L/Cp7akxxlmZIKk2M0aG7m7b4XBNnt+7hoFF5tLX2fTENa/ce1ONUFiz74i/NLNPX7oa5CyTd6+9biGmfz9FwLGFF
# DATA MOjJXuUzwQMYAgn9BgEzg8oF/AYdJ5TKXmtzb7d+vyArkVgbqVEsOWZR3wCmg6M2XTTM+hnqw1Js2UY56n3S7b4nBRrv/bL9vjNE
# DATA UE/VZD1w2yjYpQM0mmrAyR4xBQPjiwrDQY7brAn6I/4LxuQJOr0VDpFnN1bowqJKNKpQbCyktg4XAQGYCoHrN9fD4GHprD6jN91B
# DATA h28yMMmQbbYwjsvwDxg1IBpEzZsMSh99r/4u/hST57me58PuSW8wSKnoXv3+5lbuqgC9gPoERz4CeujaQfmGP5KnhZALvqN/lc8c
# DATA euWJihu79Y219f36RmT0oYlnsCjR4HoB26nI6gtx/RE8KtGYVtae518lIJR/j7UMWnR7bVAeE3n9nlcBoK5PZu7lWvRMtkiZO0uK
# DATA M3JeVvk1kGqPxRzKQmjwVPlIXvpBqwxNYe5E+WPlpD88LMQ3pVKjUb27CvoiLKRKBVtOhITivX17RUOHUZMgfnLjGdoEBHGxVQn4
# DATA jsfqDDMrvkNXHkOMx2M9wO+M+QY3EjJrYBUN4/VmsXjtF2WYC30GGdJ4r5s1JcEDKZQw+UrH08scUWmnTup5lXEMMT7HpDeYdhcC
# DATA gS5GCut0/p+TfZq3I0JLRdqsAHOGe5Hgdj86SG4W3qp2n4Jx7CC5VXyrwJAwraaBHtO8WRQFa1C4crP4LTtrNRhrKg+L1bDOR3NW
# DATA 4j7vA508EaT+PvKV91nKe18HRr4PGEtvvdc9fx+OTFCSQczy+0m7P3m/kyB0AAymsdzEljdTZlluMSq80jQ83jBF98GNgzguBl8V
# DATA HQeFCNZQjP62Fq1WUwOUHJ5K77h7yhMkvQ1D1SCKyBC0GYVn1H9Ef8JP8BNz9wBfIDaAB5DT9QvEjKyJpyWJ9EI3emMv0nkDf5RP
# DATA PbVVMg6hpoxB4WNcqvALb/XOioX2dHIqtvhPUZUoCKVRrTWJuA4FAXTH74uF7B0VgcYO9gCTZhwfLBt1m4eq20LMbYjKGjcEz3rr
# DATA 4NAiTvF8r76+W99/f2dtb+8H27sb72O6l/f52Gy9Jc7N90WBjfrW/ubag/fXdjbp2dqj/Xe2dzf/fg3SIhXdSrkxNZhi40cH44NB
# DATA 81YczzeA2UJF4yA52GvefEu0OkuUef9bxbiUKhxkdePgsHv+d8YgTQiotO+HsU0DWfUXAJZHvN7kv6KOW5Vy82Z1cRGmLln8brV5
# DATA q0qfmre+683hd7N7/3T58KDRWCq/1bzZiMqL4r/fLf83aS3y3pOQXken7XH7CAKsEZhHfRP7CUuCgtR8CPERkxjkNsGk9Nu4mW6v
# DATA ROTjaP3wSi1aXnk9S2RVAt0GXxcjztmZUNR3O5kQknsl2j/tKoWtpbojTSV4jhBWO7pVVACGj+VBW0stb37iKiw/UubeCemG4Q2A
# DATA HJGdhUfy8wVfbvuA2DtpKUeUFvupFLQFfpeM4NHZdALex9EDfAUx6EvQz4FgRxPsMHhPkJOA+NqeEPB8NGmfGKb30TDp8VVZR3uS
# DATA yLNbf7i1tg4pp3brO9t7m/vbu+9SXuDJ5Kw9WFSoN2XVXdd+loqNJuh80fkOtKm6k88ovlt/UF/bq6toT2nWY6eVglY8xTIRkzjp
# DATA KidCKpkegkvtIra4+Ew3fLEoPYMWaS3eUm4dLXTdqD1zvfQvDCd4wilLas/itSM4h0AtAg4cEJAC+KiPBx1u/hZKtCXI3C7qLa+z
# DATA gbAKAnn5CJ7FgRjd+JGgwvLaCefF1ktg3iPiC3rTcPxk752CcvIwUmaAEDbuJqPhIOl6N1B+TjLRyp277EkCV0y11nD8ieJgFdcl
# DATA rrSAOPM2mglUbBKVcQyr3LqAenkVihFbAceI1TCqR/sElVqakgtOq6IEH/3sK+KQ+eODjuDp8j/AJ9snTrTm2G6zM24fg62ll2B9
# DATA mFrTKzQSJ7pMTW2VvMrAOa8DjAW80K2wL37GDEmWJPGmmrISpkAUnhVrUsSRi3+Lb4npMWueMYjv13f3hNSglG9jvHdPpoJ1F87a
# DATA I0BU5fok6Dlk8tIoSYPzArwEdLq8+vrqG7fvrr5Olgx4Kk4irPIqfeG5oy7digpLpaLYB4XVqIy7g+rVYbOWO00102ITvnYFfbpR
# DATA Ez5OARRmjR8HCON2BuzcO9YuRlxpiaqbaxr29iERIVMVy//G7rUQ+cNEk3/zmm3xhGMdPK3sSTEXpYJSGvn5o0ebG/wqihf4MefO
# DATA +q+P6nv76f1KxKOR6YbSkhHzZ+LUkd84ya2CAq7O8H5jB4iAE9iCgbstvtsmMjHmLN1TfoX4o629tbfrrZ21/Xdiq0f57JqysGfV
# DATA 9L369JwpStKTZUCz0jPUHrtoWLp8OiCWQSSqqhKqqVxLptGQ+txYajpKPwoWRbOcmR5cvVEkvr62s9OiqxSK1SGML/B0rkU0EobP
# DATA MvVJSlFjjc0IoQA9hK1y/ZFutQZXiGNA+Hx2d/VCahpYw+APSSoCECaX8gAZALLMRqg06F1vr2QS0cPNvb3NrftyAvhUBi0FYL6e
# DATA tY8qg+4Trk7B/5Yi9rotSffrSnLaFpIHSmOd3gmIfsWA71g63ZeE+E5K1yo1f+GgeMuKgKYK5sYtenkMeIUMqS8xEQTZxVghgzck
# DATA 4CC4B2Kotl45cF5B1DF2ZBechDEBC/HjYX961gVH4IblIqi8Ixv4Oqmi8BMkb6Iae8dB5UrB2AJYkpkz5XGCB1JGQtBEdP3yHLCB
# DATA xeStXSlQfDdu2Vl5kFfjopBKVprFpqHpUdtQrN75CC5e8WFvYEI8EiAcM5uiBnys+k2ye3UL4gTE78CqLhZC3gumlwEcFQ3ZkWYo
# DATA etOid26q9XD70dY+NPz2g831/UAyNK7eMdzh6km9l2w1ROn20SIRgY0G5JSg3t30klb5KdISqKe8CDuIffqqJJeCTzu6CIpV6XUQ
# DATA joCdLKtozp037xMvHScMl5VEMWpi+euFD/gKgLvdTosPUjwYOtOzUVKQ9uhiKqoFB2wXZmC+gpJAXPGBsCFXcVQg/oJ6A+nWKdEt
# DATA XCxcB5DCB7xNeqCYMDFuVQAMB79E5XtoejeGRtEVoXGhIwhFxOJL5uzAT6jj8DoF4B3Q9HBQZs+EgwE/Q1haG443P9ZFiHR15MVi
# DATA xAEbJQ4+d5fWSx2psQV8qIwS4UcYIkj26wpDIy6XB8Mn4gP3Zu6axjRTqTXISwECpAgJFnTyk3MWGA3JxdAAAQAuYJ71gWOdq7yn
# DATA ghfiofampDuI6Wx3oglgx9Cx2m2LIxunW+mAUkVMlXgg/eDMSENgiZpSNn0pAVNia1JbAUal4zK09GiCvWYKZvIZz7g4B7qm3Jgl
# DATA rnHHbq9E36nZAlAtWl369l2FWX6qbQqsGyUc44MxQuygPgjc8+Nm8S9IbpIpG3wZSflookaqqmKyW62e2LGtluhC/5hsy2bEsnhY
# DATA SSc7VURfcfQb5j1HNYciF7blO8Ib9wizTvfcMyprP+5yvz3VhDUtWfXxu058gg5ZJ31px+8zGrRrbq9dizvnk3e83XsytIuhZ0EI
# DATA AC9tinBiw3+k7OZUSrBW2Zsw/IRFeFvb+63NLXERfwDeYLppqSaimhsxfw/AdHgl9LSAQxcTjFRTghuAeR+eHS+mcOfAmT6UcUpe
# DATA MHFiiXI8H4DMGLFr8HSS9oFILovU37ohW2JK4gxQYl+/MeJgoBRFXKwueyurkH4Eiudz3QqrO9xJTd1thRiawvHh0rhhLuHJ56n4
# DATA qhfA6Vj2KjAdW26IapMavoiartGXxd/qGsjTiZyt9DFxhFFt0fK7hoQ45FgAVTiOTK6TB/wDsLh8awNVN4S4jiFd4RXiVRJ12nFA
# DATA GOYo5mzaxQuYDHikC54RfxSV9btmIMESKB5fX1lKiVOBdzjuDVusyfhJ9sWoCQrdr+/uPtrZtziT6jKOTNRCsONCgqqqfgBSuJlY
# DATA wCQ8MRQzqQEPV9070B52AqqZ2AEYnx0gGe6aCpiyjIsjDk6hNb8wjis/vJqZ6NFpe+BzT9QZIwEgsgeZEEBh3D4iTJwgh5E/os7U
# DATA YJxpwVxZct3OBjgI3Hu0967n/3keCqQi72F/mBVAvDwV4lvvp11zB9K4i6HFCNWygX/SXDrTB2K4OpNPJ/kom5u+Rc6GtBzEmRUt
# DATA qUNu3pNNh6qq4GJ5v5AoS8aVQ8jsJ+N2p5vjbE/n8MhwgpxKDA2VEOb800CFRDF80ur0EsQts6CWvIFACKHsJ7ILaJBI66w9ENV1
# DATA yOaFxDpzHDtr9+uth5v3d9HFBIezuWvxhNQ9AF9TdgD99JXSP3uT5z45Z28eQx0YiuFOic/xz95axtkbfFmzTDy41dd0r665RQ6H
# DATA Qcj2Zw/sCgeWXYFzan0n49Saa/3znxjKkc2Vv+iggIA6CrPX61A1WY+xuFUtbGt9nZ4VMxbRmBNX72bvyUDEtpNfI5ViU1QphMWY
# DATA iVTIOrUywrwBGKABYGhCc5xYUnZYCyneUyCGWrVFFaofGH3pYfspKMGABqCAq57Dl+6B8geVcqntMUgdnCpa7CuxdAqZsrpjbh8e
# DATA 9DqxZLTiEYgO6jyxtEuWo0eI2ApXxKqyCG+GYCaui7v7LRVBxPJSzQ91Wgi7e6qTJaeoHig4jst88yk3n92+e3HABUNRXXOQcMoW
# DATA twbsBJrIYCgAqLWFBVhkS1a4ooBw7TfCuVjzlQ8x51AuVmdcMP1jLM/dkYz+HogB6EeY6aWJoNZjcA901FIypq2Qk0qLboWto3GX
# DATA o59QIpnNLCk6D5FQdMCfsV8gtw27IebbED512/0ClhJmAQ11DWoyqpP4XgwIJKkRhrhp5N6tmdOnTy4F920soSFqFMPXvmsWXdXs
# DATA a/lVzoHuSzMkh1yLxPtSku+13yNeSnwLHR5KDHsZnkyOUYEIV5U2ngBbG+sPNvXY/PSrdOJKVSXi2oBPaNzMWE30h+CKaS3T6sU9
# DATA aSoX1Odm+CR0ZKOblPQlLBOcg0MBTFCnN6gZb27Uv7/16MED/AXkArn/KN+U+hoSIV5fXloKy+AZ23p9++HOg/o+nvz21s5HDxpa
# DATA RsoTOlP6nHFUV5NwescmEwyTEwfIE0zA7CmS4fLisxRBriRY4X7f3qnzfg8KHMyZDFCPZgAPKMces6wtU0+fmalWD2P/BC5aKSAj
# DATA qBu8u+QmrsF8AC3SbvI4SV1v7x8feN3TubM4ZVdiT00bkxrWZhh7ewmjo9uXFehCU++kO0UjYxKC8wSVbtCiT3CAz9MRYlBEtwIN
# DATA 0NPvtkUPAc7scDx8kkByYtZaAPQMUMCk2z+vhLllmjok9cKf/mMuK0u64GaRR8ASI6bLWPpqphuJtYsYtp69U3JokUGbL7dNzSDU
# DATA YnabOGS0Itqnk5/HaToec+QhvKPNgnOGiBbTqg3qkm/e5JyXcfuxGDy6OVTVS+xazs41qkva7YYL+hdZhWsmCrkgbIaMRZNyYZr9
# DATA juS9B5JNuaFyZGB+4FEb2ZkxkWOrVegNBt1QUC4+xzhRhjsgV2npaO3acBkHFAHLSz4IuQWY44LkwITeCsgtQdHdRdjW/XRwtkVr
# DATA BcSUgrkh4cL4feteMVMrFhTYZR4yaFiIWpvbKVome/4yTzdrmi2qC3TKv93wWj5FnwGsqxTdbIUDXHVTc/eY23+A90vrQFNaeunr
# DATA 4N+96ZcWuvKXjJu4jqVAR5NS6tX86lrnFLXLLPYaNmTP0uVaGoqX0mde0dKe1cHUzs1CF7zSAJRjE606uPPI1XYZdr6mwH1iq/6D
# DATA +q7T0KvR9qCrMHVR0PjxUAy03Qd+nEyPj3tHPXTsgrg+GaMIIVqgdYBZaYsL3GkvQVAbLxTdBOoyOR6jKyg8SgmzUM3Pw5jYLZiu
# DATA BrhAGSiXxWoZn3DtzdQQ8JdH9spG+Mp5Z0ipN0Pprjxf6cIUUqRL11etbXf9WZn1hMd0JUV8qiTy9ajf01Tdnko+7ABTSlXDz9TZ
# DATA fz2qeVMr/5eigs8l416nQn6G8xIEnFuF5lLDZxLwdSnfDb37VTTurt467UR/ab+zXNjkGTrr3uB4GNLMc1hpFly4jkQiBKDcdSSn
# DATA c+q54XfThBDSrs8gueK1KM6xF6w9n03C16w4b4Vt9IZak6jspJpTHYeaJq1i5ynrdoj5slode2OfSugGBqRfM2Y6fH5TlJqbNdoA
# DATA Edje3ud4HIuL6hIsiP3d9j3rnDRxCDCIubW59fZ2622xwbk+oOxiajxJoIL61v7uu2YNSNiOA5ezTHSmwyLpHA4Lc93/7f1p52Aw
# DATA iE+P3MwVcflvOnEP5fb56MUvMS/XB/DV8mBIuRfJlIC1DJiJXIpnUm4LAQD6V5Zh6Y6uXFXexIjCGkQV5gn5mamxRlpmdTV+Dp21
# DATA 305TVWuQAW1KRPpJKY2e6R0NE9AgXqA2SBgJSblD0+vhysE8R4rW4xvfl4lp9DI9Ux8vqpzY5pms8EKFeIhX+LfwBr44GNxQIQDp
# DATA /QhllTYOJm9A0Xf0VSjYbnEuVx+5MeGCtFtf23g3nqcrc13LrnA9sxzsmQrU4mhW+UpNr94VHZ1MkIZA68imvCgbEArUL7NuRldu
# DATA /tXoHmmVoT1KsYu4+Gftc7huYcaldjToAm78iLLE6DxLlYWZ2llFzzyhtTBdSRWNLCXJQAm7WF06G/yKuPM/a2Zs5ViDrHJVyNUJ
# DATA eeY+ufz8xa8iOkllrykdTD6+q28wh20hWZWMo8uwYkqAxzA3No2DXxdbTqVnd7vCFgov+1wEzdgcrYebew/X9tffiV9mlTmxEizy
# DATA v17+1s+W+gfMlArp9H5BKQTjGYs687qWx+Q5S9RzzK7ZQl646lSdD7UbyHbiO/1kpyIqzqzezZ7j5H8w0ui4Dpuz0+lk+xeELQN2
# DATA ohEIiTNzFAV7fZEiLl/BsJOpjfpKjeCvIkoaXz0IQwaCCCPUsHeiw3OKMR0Ne4NJJdoRkwCBxNEOKloWB90JXLIDtbKyAaJThyW8
# DATA 34g2oqPhCPKaKUVnp9c+GQyTSe8IVJiTIZ0vRzIt+pVM9in2+JYJYZ9fDWpsh5mmryvzIo/8ybeZWyYcDn0o5QqvT+FpX6QyNpm0
# DATA bOE66dmjZVRc06JgAP7eu3v79YetnbX170HGFOnZJC6CO4/246yRBvOmGntgHU+eHXsbDDpEAI6R/vU7WS3h/M/K2GocUzJhK996
# DATA gwqrK6n3eOLcgDcnEfrV/ENySVBwnZKK97NeIibhxAb/8VRKqaVVDphB7+ke4i8WzByXlf1TSol48rD3dHNQshJgVvAl5FX0qkwP
# DATA gMAArQm+mpjKGdAGgrWHd5zr4iJOgwFFg5eidqfD+z2ZjkSvMBJEvVgMvAPoLXw7LdzxbJKBuhV8lOh7AWPuuS80JZw/tBBOK1o0
# DATA 8w4QOzwTdYpqWNXpmVetTUiIBKP+uYwlE1ughBhizluHw865jauBhdSNM2CP6A46LYkrWIBSaYUITLEQrxOEZhkAMWRGTAmoGFBS
# DATA BiqwIBZLCLGIaAtx3qYfdAcnEylxgzELxu36m+Lr+u0kNPonaJgmEQPrsKb8FBcvjf7MwPhsojLhALR4RrgNeZDnQ6ZohBUA0bQ9
# DATA 7rYYLQB7w6NlfAQTlJggEsR/7iEgMd58sIViumUXzz2kvNWl2yBgSfNW/Pb27r3NjY36VnyRQ8UrbxcyGyn4aN6v75O3Lf5CambI
# DATA F0tyRJxtD9cdWwFMM5o39oULh8jmaJ/SESQg+BTiRVByU2j/YqqfbVZvlBYbqiYrrFNn83p7etJN7ahEZ0zpD73ZlPBOi9m44ISf
# DATA CLfDla8ugix9TrF5RD+nT0tXn0YiOI7mnb83FEr+kq1b7sgUBXsl2g9EHufs2c723st2rY8cWVGYwYRakMDR59yNZiaJcX2ELa3C
# DATA PC3etj9uD5Lj7rhch8ONYgVZ/cZvC8qo9BLBHHsTrZpbir4Dt5aCLoMqSxsk99qImXE+DQREWj08dxD20+lLMdMdwxBhoWaJCIfz
# DATA M2G80FfABQLxTjAunnHJdruPe6heuPi6t2yIMLGnL0mcuPkW20cUT/nXSZUrd+7+FRElrFgAw0GHhn0VtKk5Ncf/Q4casi9NEqOt
# DATA WCH5SPermZ/sV650NqQSOYmF35D3fwbyttW4XxNhmzTt2Waug47TZWrrcrBqXQ7AdPf29qOtDfdy8JWqRa0OfZs8eJQCCLaT6VtK
# DATA +p5VcU5lqZH0mK6gS3LX0ZiLzrAl5EGAh7PumObvwBPCBUitIh1zaJl8r3kopRABjVcUVB+SsPE8jAXovByydrq/49fC7LBlxhTc
# DATA 217/Xt2kcrM+y2MUPW5M5dNEKqDIRack1TCEuY6FqsFqJdD1XdMxgRVV+Kd1PMRkQZhgtQf+8JxcE+io1QIpptWKZdbjcYKOHGL/
# DATA 4efK2vhkCjCGO/iLyrQFFtKWkIGOWq2i8SbkJ2u1+ZWCdnFE580d1IAz0DB+E/ez4WiyqFw2peUmWJl50h6dDgHZuEYgxygeaqdJ
# DATA B9kAYdJl0KmYirJEwsSyMrSkmTkMGQeZWYiU58U3037vtw+7/Yzf0cyW3QR4g6ZXgGrTjN8ZvTejBONScic4mJXL4h8oLfVPEKqK
# DATA h2l32mMb65KLLrmHbr71p3AX351SvhtyK6G9rWCrIVcI0IpOqiAaqtihsDoOaCHNvIFvkXkDP4oJ40+4OvwZV4I/46xLdPRwu0RB
# DATA Js4kAO+7TXHwE37mmeZvPKvZjXjUaUG62RCubtO5GuAdoatFbE1dV7GCDqty2rIrM/dYRo0afwIf4tdeR69NCJWe9NJuVcWFv/nm
# DATA 3zf/vvn3zb9v/n3z77r//W9WCcfPAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
