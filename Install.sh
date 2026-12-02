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
HELPER_BUNDLE_SHA256='9daf53de68eab1ed86aa9907bce0467ad093e80faf174aa6162f25fd979b2e11'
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
NODE_SITE_MODE='' NODE_SITE_PORT='' NODE_INBOUND_PORT=''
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
Перед действиями CLI: apt update -y и apt upgrade -y (кроме проверки выпуска и фонового обновления панели).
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
 for key in ['nodeDomain','nodeSiteMode','nodeSitePort','nodeInboundPort','nodeSelfstealPort','panelDomain','proxy','apiPort','extraServices','version','image','ownedServices','tls','subscriptionUrls','subscriptionPage','subscriptionPort','subscriptionTokenUuid','subscriptionMigration','composeEntryPoint']:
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
    if [[ $COMPONENT == node ]]; then capability_options+=(--node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}" --node-inbound-port "${NODE_INBOUND_PORT:-8443}"); fi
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
    local choice default_mode=selfsteal default_choice=2
    if [[ -n $STATE && -f $STATE ]]; then
        default_mode=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSiteMode","selfsteal") if s.get("nodeDomain") else "selfsteal")' "$STATE") || return $?
        [[ $default_mode != standalone ]] || default_choice=1
        [[ -n $NODE_SITE_PORT ]] || NODE_SITE_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSitePort",443))' "$STATE") || return $?
        [[ -n $NODE_INBOUND_PORT ]] || NODE_INBOUND_PORT=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeInboundPort",8443))' "$STATE") || return $?
    fi
    if [[ -z $NODE_SITE_MODE && -t 0 && ( $ACTION == install-node || $ACTION == migrate-remnawave-node ) ]] && ! $YES; then
        printf '\n  Сайт ноды\n  1  Публичный HTTPS-сайт (все интерфейсы)\n  2  Selfsteal через Xray (локальный HTTPS 127.0.0.1:9443)\n'
        choice=$(ask 'Режим сайта' "$default_choice") || return $?
        case "$choice" in 1) NODE_SITE_MODE=standalone;; 2) NODE_SITE_MODE=selfsteal;; *) die 'Выберите 1 или 2';; esac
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
        domain=$NODE_DOMAIN; suggested=http
        node_site_wizard || return $?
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
    if [[ $COMPONENT == node && -n $PANEL_IP && $TLS_METHOD == http ]]; then
        info 'Для HTTP-01 TCP 80 временно открывается во время выпуска и продления сертификата; затем снова закрывается.'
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
    elif [[ $TLS_METHOD == http ]]; then port_free 80; fi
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
    rows=json.loads(subprocess.run(['ip','-j','address','show','scope','global'],capture_output=True,text=True,check=True,timeout=5).stdout)
    print('\n'.join(a['local'] for row in rows for a in row.get('addr_info',[]) if ipaddress.ip_address(a['local']).is_global))
except (OSError,ValueError,KeyError,subprocess.SubprocessError):pass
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
        helper node-proxy --directory "$DEPLOY" --domain "$domain" --node-site-mode "${NODE_SITE_MODE:-selfsteal}" --node-site-port "${NODE_SITE_PORT:-443}"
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
        local -a renewal_hooks=()
        if [[ $COMPONENT == node && $TLS_METHOD == http && -n $PANEL_IP ]]; then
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
        { printf '#!/usr/bin/env bash\nset -eu\nexec '; printf '%q ' "${renewal_command[@]}"; printf 'renew --quiet --config-dir %q --work-dir %q --logs-dir %q --deploy-hook %q' "$ACME_ROOT/config" "$ACME_ROOT/work" "$ACME_ROOT/logs" "$hook"; if ((${#renewal_hooks[@]})); then printf ' %q' "${renewal_hooks[@]}"; fi; printf '\n'; } > "$renew_cli"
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
    if [[ $PANEL_IP == managed ]]; then PANEL_IP=$(python3 -c 'import json;print(json.load(open("/etc/remnacust-node-firewall/state.json"))["panel"])') || return $?; fi
    if [[ -z $PANEL_IP ]]; then
        node_acl_without_panel || return $?
        info "IP панели не задан: правила доступа не добавляются. Доступ к TCP $PORT настройте в своём firewall."
        return 0
    fi
    if [[ -n $STATE && -f $STATE ]]; then
        https_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeSitePort",443) if s.get("nodeSiteMode")=="standalone" else 0)' "$STATE") || return $?
    fi
    local api_port inbound_port
    api_port=$(get apiPort) || return $?
    inbound_port=$(python3 -c 'import json,sys;s=json.load(open(sys.argv[1]));print(s.get("nodeInboundPort",8443) if s.get("nodeSiteMode")=="standalone" else "")' "$STATE") || return $?
    local -a control_options=(--api-port "$api_port")
    [[ -z $inbound_port ]] || control_options+=(--inbound-port "$inbound_port")
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" || return $?
    info "Ping разрешён с $PANEL_IP. Ограничений по портам в этом правиле нет."
    info 'Отмена ограничения: python3 /etc/remnacust-node-firewall/guard.py remove'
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
import json,sys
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
for value in [directory,panel,sys.argv[3] or s.get('nodeDomain',''),s.get('apiPort') or s.get('nodePort') or s.get('port') or sys.argv[4] or env.get('NODE_PORT',''),s.get('proxy',sys.argv[5]),tls.get('method',sys.argv[6]),tls.get('certificate',sys.argv[7]),tls.get('key',sys.argv[8]),', '.join(s.get('composeFiles',[])),', '.join(subscriptions)]:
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
            completion_row 'Пароль:' 'От 24 символов: A–Z, a–z и цифры'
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
                completion_row 'Адрес в панели:' "$address"
            done <<< "$addresses"
        else completion_row 'Адрес в панели:' 'Публичный IP этого сервера (не IP панели)'; fi
        completion_row 'API ноды:' "Адрес этого сервера · TCP ${port:-2222}"
        completion_row 'Порт в панели:' "${port:-2222}"
        completion_row 'Подключение:' 'Ноды → создать/редактировать → адрес, порт ноды и профиль'
        completion_row 'SSH:' 'Отдельный порт доступа к серверу; установщик его не меняет'
        [[ -z $node_domain ]] || completion_row 'TLS/XHTTP домен:' "$node_domain"
        local site_mode site_port inbound_port
        site_mode=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("nodeSiteMode","selfsteal"))' "$STATE")
        if [[ $site_mode == standalone ]]; then
            site_port=$(get nodeSitePort); inbound_port=$(get nodeInboundPort)
            completion_row 'Публичный HTTPS-сайт:' "https://$node_domain:$site_port/"
            completion_row 'Вход Xray в панели:' "TCP $inbound_port — задайте этот порт в профиле"
            completion_row 'REALITY target:' "127.0.0.1:$site_port · xver: 0"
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbBFjTls9gwtNtkm2TMac2hsoapAlhpAwSiAbKrNCNvavfdGeOP6F+x9xP0D
# DATA ste61not6S90/6M9r3wVCiR7ZI1j12pbQwCVlXny5MnzzpOHB3v7R6f73/t9/qvDv267TX/hn/u3UW82ml31m/ze7XXa3/Pr3/sO
# DATA /i2zRTCHIb/37/Pf50ev/N3nz/dPjv3P94/2T3YP/ZevPjs82PMPmTK8L+N5lqRTv1X1+/6fBNNlML/1m/Vmx/P20tntPLm8Wvjl
# DATA vQr95p/Ek2lwE1zH/g+vFotZtv3kyWWyuFoOa2E6eTJXT3/k7V/H89t0GvtJ5s/i+SRZLOLIX6R+CJ36wTTyoyRbzJPhchH70HYY
# DATA LJIJPkzizEtH/uIKXhwnYTzNYj9Kw+Ukni6qPjT3w6tgeplML/1kgb1P04UfjMfpTRzVPM+Xfy/ncTAZjmPPO7uKfULDaBTPU//z
# DATA eBrPg7H/cjmE7v1DGQI6CvzRPI6rBOE4Hi308KN07mXpaHETzGMCPV1cxXP/dTKNMh9gvUnnr7Oqn83iMBklIQBz60dxllxOecrQ
# DATA yXIee2GaAiZgnoDtG0AazDGGwSaT5TRZ3PrJlH8IYETodBovsF8/i+eAHl+NX+MJCWgZwuZP0mzhFwA4mwfhAuFhCH18quDyAK5F
# DATA 8Bqa3wS3/m26nNPso3SCEGdXqidCdkyQUSc13//sFqCeLuZBtqh6+GIxSnm8ZLqIpxHj4RJoK4DvcX48b2U8wCFSBVImoTiAyaSX
# DATA 82CyuQkdTRBwxCmSABBdkEAr7M4sE+IFO0kWmb8EHGaAuK+uYsB8jAsVvMZe8RWNuCo+wlfnMRDKHAkMhhIgq0hm3mwOUwMMHD8w
# DATA aXvxDayLq2CBM/eucP8gRi2MW7uBN8EKfH5Z8DO/ZJKEHiZ+MsIugZ6yq0pVDwFzCOPkGl9ezkPsMgKimgNxTf3LeEE7h170bmBB
# DATA 4Kv1KraxVl0PD68DIn2ALWTosJMp0OmNR3DKAsFGQDh1d6+n6Y3uN0qxzwx7BvzimjyLr+Mx7ouMX8Eh7qMpGGURhwumIGJOmceb
# DATA 6QbIdhEDS/LLjYofZLDoC9rLzMLSqTMdhrLcrMBMYLk9hJB4jmIIN1dJeOVfAhIzAn8cXwI4xMoyYpjCy6rW0nnQ5xPakFEyunXG
# DATA g6nuwl6GjRMhgx3C9EaAQEBjBOQ2jZDckF6JVkuaMhJGi5dMYOLXMTLBDEgqwo0F7RfxfBowA9VbBUeVtajiKsP3W0/Rw00CtDkD
# DATA 3hjhSMBPAaIJkP11kIwDYJe0b5h7RNbKpF4yDdP5LAX2hRvgRTC9tRus0Cr+7yoO5rD5YRsAWrwYOljOg0v4OmTUzONsOV7gxC3O
# DATA CJ1/AawcJlTNcUSztwHyCNfTZZFZlReQuwUk3fojmBWvE85xmC4XNS0O1sgBllWI49e0JLyWCQwoOKbJjOMFAU645g6CELZFhpsC
# DATA 2yi2jaQJw/o4IYBsHAcZS67Ms7fmIrW6qn2AzNKcxhE+sF4sc4h4CJHZEqgZMUlois20bDCYGjJDDp4ApqUULM8Bsty/WCaAZ3rG
# DATA S4dkg2w6J7YAEiTcJFLMxGJHIxcQhd/5cjoV3M4VZjzaFvwKMAnuHGA5wzZAskDJsgxLlp6r61aFdfECaQY44vVKkOa5u6ps9tU1
# DATA FSQw8N59wOMun/rpOIKpi4gGfQLWBGUBtL9/PZGyaOTsincJNwfBFGSOTAG40skM2/lZMoGlmvuXaTDOCCNAFUkGMwXI4G1gGAYS
# DATA UpU0omUOCqaXh6xeyferIPOYYHEDI5tf/6IwS7V34DUaEVdxCcIfRZXR5oS8gQmFCUoCeClj0Q+8MVkQG0MuhMwVerD4q9p9jPWQ
# DATA NalRirofdrp/8uLU3z165u8dHz07ODs4Pjr1vHrNfwacdsodQ7ONM4vLb7CwpyVWs2up+T24AbE3rSNvADvOQNzHAcCvxc7mOAHx
# DATA Pw5uRLwFsxntz5wK6SkVEncpLHYWTxJExzLEjTUJstcCegyKLbF2G3JkxnpE4uK0BQXfEa8BMUdPQe77+wEMJU1Y/Y0i2NK02pm/
# DATA ASJvA1ptyAtxtkGo38BVAxUAxNAGsdghSqIogR2+hPmjkpDOL4Np8rNAIfws9TdYIEIXDBkjSRkDozkIOlTXomBGqjx+mYHsUAuB
# DATA 73go74ChZ1fEI4gBsehQAt6I5qpgFzDOEkSYOfKFqRe/Aa2Y3mMGYskhAg5QITs2EMCtDb4hMHkg28YJMnh8BYHnTxvDgIXTBg1s
# DATA tyINYCMEKT6HFvjLhiAiTgRcEG1TPaIstNU59e2JIiOPBcHAZGfBJQjnVRxHRCCkcLHZASKKxYIIJ8/G3E26HEestKLWEwGbDxdA
# DATA sgCF0l4S+DpOlLYACzPClSDdREgNqRz2J7Yw6wOboOrHb8IYFjl+E4fLhdhwuKs9ZGigQSH5iPrE4hdU7uuAlWJcr5cyTyQCUEnG
# DATA S2CLmlN4Dqco02RTI4NttgG6spLwWvURUcO8n/VDFJyoO4DqAgYPaeW0VGhXXQNLQVmZgd0wHss6AIau4zyh4/7EnY60M7MmQBwh
# DATA nuLg0rGHZI+9KsMhnWtVns0CVL5isavIvFPGZECqI/Q5T5eXV8D/NUZFJPN6gwzwwXSbZqNYJDYrsWJIM/yAF5ZkepTrmLunH0YB
# DATA yHDA9Wwc3AKr2J3hpOYJLtMhaclHKZidwDKU+hC/WSBx0HzJapCFC3i8KfITwjd0NEmm8A1I7Doh6eyN4mChzSdU7fXIsLsDa2xD
# DATA alMaX6v43gIWiAW74ChYiHpB0wb5OkfD9JbkjuI4flmIVejCnoS8kIi9JypOpCwwxVYzYpGMU+qD+jXsWAkShvQKDCWUQwmIWl4W
# DATA XzlCDNs+GKHdZ60DyNGMrIIAhs2IZ9IkUWULSLrAOs+IGRv5EniwW5dVNqsZ47AwaE4yc6GeJnG8yHj8cA5P56zgNGr+Katxe6AJ
# DATA iTTfsDS7DTa+HTbEAh/tauBs8Hji8HZyYvB2tDcpbYNkgWLoePjTmLg2dm921TSdbopapjoNLGZ7ugiQYUX+gUKXedlCIe9DZsIJ
# DATA PQObMAmTYOxlqocIlQjWygLckuklyDhUn6VB5g/TCPZRumq36IEypaUzDhD7uN3DJSpwYrJNEAljsL6XYCqhzhqLAZiR7Qb7gqyf
# DATA YJJCO8sCw0kTPxW2orpQ63N6m+H6HibDeYCMbIOloXBiozTI3tQiQ2Spp2UptUISAqUvHcdC8eWggqiTtyOFgiksCvADWRvgbuHr
# DATA 4JIZ+4vgp4CCPWBS6VS79liPFF5kVAAYgJp7VnPa28MKK+9A5VPWq5idKjNAAyz+NkDkyri45YHMQJ9mERb4q2RDy8XAgQah24oc
# DATA ylaEiDIgSH4YkwfxANS8623koNgQosGtlsKgbwAuIVTYGNgUNTNgOIDMUL3klV+D+R+PkbFPI2AeGa0xowZUUZByCgfKOhRjDVeA
# DATA G3vlBMngtoJSmCfIDNulCrDJsiprIjh8Mo7nTIds34GealyE3A72kNmyvNeAASzMe9gnbm6hz70UWEM2S9kTwgzGYSSJ2yORlKBo
# DATA PPbyxuU0jpXTkVT3RYwYhs06HgvpjBhKM1NizhUCi8xaazByaKW2W4cnyuRO2AQOOVuQp4R8o+kYmqVo02lNwfFsLEAti5nM1Y5T
# DATA 3ZYyL79ZCaU8kfHmbDmfYc+LNGWFWx6gTWvcOOgMVR45RbnKdWIpmYBVoAhEJpvcLsi4Jz3zsrspGVqY1XMkzzcBboqqX7SOnhb4
# DATA lvqgjTJ/lIxJj8rSEOV4xJtVVpMfirtT0M7+xTi/tdhrHYHwErRxmOF2GkzYL+KNk+lr5NnLoUaN0gW07r/Wiy9Oj6qnhOgQffaL
# DATA ZIK6RxQsAuUlEcOUTFgmhRFYqGApLW7ieMpI9mwYLI89YDdz0MvbowirROMOBWk1X3lS55mHXtd5rDaBHywXKQAs02PLa3VkZziP
# DATA h7sPEneb5jmedmJmwUTPqlnzPwsy4EgvtfGBxuIuWH/s1fUvKVYQFahLRIzqsVLZ0I+AMmbF4/tS+UIRzRSSgBlcp2yeKM2N6WmB
# DATA 5OdZfghsPokXyq+ixo/foH2ToJYagKaADgzyRy+n42SSYB+un1jxlFXrTkxQME9AV+f1UP4vtImMrUhmqXwn/6kFDsk+9vRKT+zL
# DATA mpKfkQQKCjr4kC2SBdgErHmbzvPzAzE9TW/ABL5k5/fckzVBP2+QcCBAO4pxX1wHY5bKmUHp8Na1/mB5vwaTElVitG2qhBbR+tl4
# DATA dYDKTAwBTFgMv7Aire1W22EE4m6MGlEgK6FCdwThDfqZJEyEfgQgGQrjKGhEQc8NLj6aTFNYliLBMPfFEOVVcC1+ygkba67uCtbD
# DATA eJnBMozZrgC4iI8rfyhFX5DTAT9MxsxvsZ3xfyIzFseQRacqTIMewFvChafoP8sbDLgdtUlHrhXkVvOEdTKRC4xhT8w/Ylh63Ygy
# DATA SNpcLbVT3AEyt2ieTNWfLDMUcrgyNiZgQ9ACDeOrYDyqyu6mn9jXkKCblr2BCEqVtjHNjaYOiLhKhuTCALTThlGGPHvBOHTmUY96
# DATA GnFkJg6Uk4k/OiGfPK/XVTJjwQNv1jD2rbAmLg3onck9TObhcoJ6P2r0TngbKQQ1dPF5xg6FEnOBeaO30vdPSUEUJ6kbxX6KnhYS
# DATA IY26h4RFUQVAOAbesmB+C+C1ashBMBKG77/ioBEb3ye8VZ8janZBPm3uEcDXqD5Cn4e0EY9SZ9lQdAJxDFEug2YbaTGPGtJoFLMH
# DATA AIa7mqbj9BLFB1iQAYUYDH4stw9sd3+0HIP0HhPFwGQvZV9IezR8QOlqNJTQ+erg5bHFMBZzsPuhzwiMVw73NOv+M0DBZAivN/r9
# DATA Lu4mT/m/ycWqiEMRaYzuIEZR6CABhkQpruagg8O8sYgbuByyylHWANGAU5VoICwXWQ9A9MMEJEd+EAdjvhrNd90iHJqxX0Vrj9HO
# DATA bBSU1HmYEKkIIy4QikS8KJtRbQU9NL81WQCyUy8Lx0EyoZlQgH4hgorEl2/SFADBjrPdNqnIBmQNHH6Op8hVyWAEVo6qtq3Qki5S
# DATA 5W1O3DSZM43Bbi0JMmVmGpsrS+YVYxPWrl3zzX79UiWT7LHDzEgdWdlctomalEjkUuYoMCxQdPw04WgaIg62SbKcFLPmaTYDsz5d
# DATA ZmPKdfEsNxX8IjEepOkYvfCSEnOvM+up9zqOZ7ha6L3Gzcq/M2PRSp+rJqHCM7310EuiFJJrHXGJxE7HYNJcKd3CeHomUMFkFN0D
# DATA gOAvGIKFGnL0DdCjfGpPCYxL2jhgqJn4wRofF7RKlafa9XPrZeQUCByEEjKQoqapfEbxY5BqLwmqDp7aAtgPBf5h981mKTK7uXED
# DATA SpIBh5dQtR3FqP92bDJ7oTQ50YElj6qA3mzv/YpSKrpF3u2lrepEtELnJfGuKJeXTa+KMcSeVgjUoraLaFWCVrEEXkaSn2EE17bn
# DATA BRVSUtmfh2I9BETdWq7DQlIkNAuSvEQ8NkAH7P7B0OI15p5EmFHgecNvNQZlgJkwZZGpwHvAlsRM+dxWcOP1lAosVh55ggT6TLIV
# DATA zAM0chRScbE21myNDZhYWGE9E+ektFJi/sDW5tqitfxpq9E6ifGhLxDa+Byjh9GA5tMsizMVlA1MVMt6+QZkMHu7MVDOG7tq77Kc
# DATA 6NY8wANEEcqA2RIxVRU/IEhtYSDGleRbkS1ZhWW5DObRGCPoqC2jd/sKtwM6zMkRGEd5w4Mj8NM0Zz/ZeFNWplHIboJb9h5aXhVQ
# DATA 88EkSZC4WL5aHUrKFGVhZTEAy1xZWHzETqmo4h9Ywu4qyO4JhgBmiOewzsvhCW9tWOQp4kL8QI7oyY9ie46J3NkOUiP4a0dgScvR
# DATA Bu0lIBOFtGbSyslDzs48LdtdnYepg3Gs8CRRsSieYVbfdKEC166TiBN8QLuecuiGFB0nQclRTIgruz0AYEPyt6uIpXK6sHowwWgH
# DATA SgHtN6+iYYcmKYaJr9PxciJ5INkixawjfOaEB5X4tsK9U28juLxEssU4aqIgNSiiyS8yJ3NJiWmB3FPuTValSDByFgkA4Cg66Ur/
# DATA JUlV9IYxbHZEifimTIRdjFM2OTAcNCXTqmj5KGIO/69mZDyOYbDkFDyz8ZDD2BLfRCONfFcdAeV0bUl4BOqFCMHnsDSFEtB1ZRS4
# DATA crXcYlbjGbmVAY9FxHfWii8rwDaBbQh0s4kZbsTNCv1VucHyKgjT0jQ24hBYjAjCPT1WzsFNohyME5AZpFdRcO3qNiNdlaX5wisb
# DATA j7H1tIAuK1VJ8gmmic6Y84qdb8kb1isCP1rO2auleubOvBD4UjrhyD3RJ3lLVTodcRnO+GRB/G82x8C7maMlPWXdrOoTD2cdDKQn
# DATA CHncD5hoeBsHc3acWk0yz/IBKfVuxvKGCBmMd8KEpfaxc4cdCwQ+CH0MqWDkQIw9JXdF2Kq0NwszEjukvFPPKLX3eUtZJtuLwMkH
# DATA DIVoN2tdftXi9fYYsf6j17uq4pCkO4PcnaQcaRcvDWyjLJ1KIgcHl9VYaMfYkYMk84ynSSulRDGYZWtS6UQxX0fNqOyupBEGqP+J
# DATA 4s86ldCoxRlda85eHsmPsBbGpTOEys5SLAJMaVUq55aMwUy5bNgFm4ZhkJG+xGYfhqcxJoDGO/5GWpKnvLVWmnZUDDLLPL0ZtK3m
# DATA ydOhUtW6Q9ZY1mzcodg6tCV5HQTNHN8grzdoFID+8iVa/rRVmDIY5xVW8Bhbxt/rJkgWL6jYKuz7D25Vgor5kQemFfZGyzn72Hil
# DATA 2UWrNRhRwX3LhnyQnnLWpIUWSqbgYC1BQKG7WQHby1bosbqWTDzJiePtqTMwhYzL7Fnh/Uw8ClFsvCG3FY/zW5k5ZTaqJcnJ8hZb
# DATA 8pBNWjRAkqkXAqO0vKkg80H/0oLdmlkWUI83KtF2lHBgzVuzAU4chf7GZOKCQptRqkjxq1WhdYRQuQLtkzG2LedmogMrVyzdRHQz
# DATA pFCOw2aOXYaaR7x2FyzJfzaL4/nmIt3Ev5wIpVPfFDbpLEAyZeuag2MxpVgwngpiw0XxMtdXNsfkauaMI2LoshwSu9UJx7QLxMEh
# DATA Fqq1zSM5RYC6OPF9IBLLLWeBhRo5uu1t10AiMQmcovYpFG8aJHknCA28S2/DoQ7oRm58YYWJ6UQcdFCjlYOybYMAsSQmZc1lywkr
# DATA 89REGRQ608db4JkvmjMsBZmkaPvEsGfspBHMNrFlnmoMci6YgDSseikSKzwHCzZSwZzMSCkVQdWBXxKcY+7NnIEgHy0a4LDJMfsP
# DATA E+ZQGYf3UKNMprKvOFlQTYtZSX6yVS9Kl8PFaDnm/Hzji4eFScfXjOVRcM0p9qQRBMQcn+dyiLT2oMUKZStZSUZoXlT9DQdRTiax
# DATA t7idkb6WcgYZEJdOpQHiDMcBb34Fu+8a+SqKupQzfHF+cJ8nQRsjoDNvJukk19QDI3ipoOQlit+gc5ukExHzjD3kADgdZpGTLwgY
# DATA Ztlola4Q7TnI1WJZfZA5jttvEVDmjWdkOQrjaIkaLaMKPax6AAZ3OaWuSYbjLzCepOqRZ560AKQxcvuxsymW5D3rFA/NxfM2Djh3
# DATA hc3QA+JN9FmlyNgbzMqPm8Ck0iirImWEcYTu8irmAFylc8nQ9l/Ht4xcZnWJ6VuxVkKwJM+Qqc45M6unH7ICH4LKR3MARO7jFRyt
# DATA oUNl2Xr9K3bAQ2+Lly0xVS/OCxMJvoGNvkRWsJwSBxXV1Dm5wQzLUxwST7SlnLoHy4XBB2YC7IrheXF6CoX6hjEZ026UBOlmiKke
# DATA eFALVu9g5ASWpitM0nZcKmYv1hYOxoEuOy9lJIfx2ASzcWuyYyxtPAyXaC1lng7rsegL1FDWLpTciZHtW8QuDV16zlpicofkE1ty
# DATA TatokmE0ixdLPOSq9EqPrVZK2igXOgpdCDNSCeEbaLE/k0TbNRofz9v1BiukkoNuGNt2pyen0dbtMDzwulyoo2XGB6y9KeQ38RI8
# DATA sctCDdd6mnJI1NLt4O0FHVTlYAkqcbf2zspRpBySYu3ZwTilrumEK9tF6RHVSYcsN06OX1QkdceG3rJ41k18NUMt8HJdqB1md6cM
# DATA a9QMKQlbRVWInJczdMlyloDERWi/mi2jsTC3JqJPDApVVYWQvBXkaFpOHuoURYQ2XwJPafiiwEcxOSVuruLpSoAGmVQ8HumUAhXk
# DATA i5CPxZwURHLKHI+ztDQ1EMBynaRjRAdPbjnmlDVk1os0xOy+kYhhk1UWhPM0y+yOKFnhnn3AHGHtKiutl5xediywcOPwKRx6Wfso
# DATA 1JE6Tx3TB7zRWWWJLvi5fNn1ybJePnVM7E4aXVl/wJ6JF6IKCNrIDQIMaAI5RhSxnGJwgQLR6ASUVACxngBXvZq/a+IaZzE7LDes
# DATA 30yoAA89zWM7/QSpW/KEV9yHOuIyvFU5KXyCgI+0Ua7dNOYDLvNYCTsTmKp5xUDIyTGJ3UiURqUQcBRJBRBIdQQuwNkTfJQLc6XY
# DATA 3gZVmY+O2EnatlPJyUvwlCDlkA372VbO92BeFxnSQSHsHnuVVXa2nT2qo5nsfsMnsvdIfTeRGU8x8lSdz+W+OehTgAVVEeASFRFO
# DATA 2vdWUiUwgYwFj5p28QzWpIawK6koSQQnEcgBdT54AWxzkkriSPEgKsYbLOQ4DrI3ctFgkJuR5pHDv7yGRgR1yq9l8lUlEpPeCBjw
# DATA HhptYDmhNc4Wx42aYC7DuVYxSXLkJPHWgI8cQphhVeKr4uEgG8mN9riZZxSGU6UJyONamAVhRqPspQUuIZ29UKlfquRFiueGFLe1
# DATA iZsPmUgSGOZ0AJwF4Ok1pMx4UZWNCDIQXdExX0o2o4VTfVfuZRJuug494sDCM0nKIctRJSJgzAjjSHQoJFFKg/YrqRTeonB/5jc6
# DATA xDwb3fzYT1GfREf/iT5GSabJ/FoLKnNQxXIBc/hKp32AhUboAWrXrv1MK/wm326ufIAr8UpP4pUqoslo5hAX6hYBG9LJgiEOK7jF
# DATA dYYX0IO2qRwJCyt2mUy10WooEzoxJ0f5WZEJQzabhn+I50fnr4lfehY2bugIWmZ5+bRThQEIdAkTBj+qwALIYspZNHZSkPjDhVX+
# DATA CKr/Ekz4Awe/07mFcW1rKyB5gLiCCXJjRhoGMJCIchljczBJcDqcoSdmBLnrJ0BD+JRHrpqmbB6KPke4yHi8kU1BGBSeTJ1UMQM5
# DATA ZQfYoAcLzyD41s1uQB6bOdPzy+pUaG6pgCdWeCdxRRryGOBRguVExC6BYWnbOTUSNQbK5zNtROpxEkxhn/pQLCg2KeVfeyycCics
# DATA We3Mn3KpWPkMC5K06EgAjQw50oY4xD2dykhKCc5Y9hTa+iriorNGjWtbiUQ3jS2iPDYxUZRMTjhFnG2UQLZ5UbqNJVbXZm4FbNop
# DATA FRF0xtWJGFYr8pFRH9MZKdQoVuo/afg83aFvdUj6QFERAj6K4eTz2gqbJbeLRIIhQ3fmVqjaPvVpVaty49WUslUANdpZlH2dLWGL
# DATA XUvCyjr4jT+BgGXVNC1wu6zT5Wm2HqnUJNN1OplOybKP3lQphQIQQPgXB8AK2bq1DXgzyOtk6AkxYbQuJHryVoIOjnIrWvnuSgKS
# DATA tXfS/G6qKiVIUq0lpGoOhlrJPkpP0qUxkMMtlMps1PanHlvrSJ52pEEmKxY/iAKAdqtG5kQyZb+ByYKgc1P6jIOpD5RbMzluTOOj
# DATA WMtA9dUUtJrahvYrKpQwD2BM1kkHNsb1aJ6MxtXSrtNELELKC3PPAy0E/Ngur2SX8FA73Y7xEwtZWHVGVo/uxOwHQfdTAM9mVw67
# DATA aqCD4gsrJYpUbczo4zJgZCQXqnQL0Vvnni7VxnFNy5WcV9h88uOQF4AN1YqnlUYO0ornlpxeYFiMC/U+5wwQ2OyjZOqi0D2IYs6r
# DATA Ir0GfMS9anKMpHNPOsfCRbStceOMJFbIbQ06gAlRcQJLJyHPL5Yp40Ot3bofkZYyWsg60AkCIc8XYIWmhHPnyMyjUOhZKLRmtDIh
# DATA 9QbNI4kzaybewzORik4JawOjZI75H8kk1oaDEWjCYaDrtfSiznyyhlkxNpeXB9ekyodLCfmZXjV2WzZ2PcmXAHBm2sRloND9ZvgC
# DATA PlvZXa6zRTvezH5EfOnthc5ZqROBGhNZUBoRKg1CD0DTxLms7mOWszY01Bf5zPTYkaQyLOyFtta/ah3R8v8CdCWyIFNdtwIrBznl
# DATA ClXk32iATi4u6i+e16+Rd25Gx2wwr1FUTQnsfcFnr5wUf5U7aIctgpBLOOTORIFg5LQPBSRaBngazU4Ssc7o7U5D4JYBJyTr+h2r
# DATA KXfkaSd1WOIDgQo9AUwqO/6BQLRngSXwYBEhYu2aMpRxH2gcWceLUZmgKKZTBsdOs0X+zHvRTbQtkhucPZ07LBjLOWG2+LgAjLXr
# DATA hYnLqbKCRXBrd6HDTNd84SNyjOSVY5BMbKJHiJgyOFjZ8Vz+hpJdUSveVdJOGoji/Cy9AVrGgqFAZCq1BF6hEkma36w5F+RGOxx5
# DATA qrhTZqmyqzaiNhqqclS0qvUD9gXLinDhERozW3KIgHQtB6nuPkCXsBRRwZCBOqLDZwcTwtjw1j2NY+mLpsrV7tTfQB8bmkcmKrPB
# DATA mr0dp9GRIB6FDxNy2SW7LBSrWyayihtlTDZWzPmmYAyqNpTfxYrGah+TeH7JNGPXnCKutm6jclY0Z/CqPKipvzo7Senm0A0hGgSF
# DATA PVdkvdYC24yDcz4wNVU3wGwZ3JyGi6tceo6BcPj7toSH2OKITvqx44QCj2AtAGuO2BBYjiOPPGVGvcJQZZIuKfWeNSxQlcdLhEtO
# DATA 0+XPCqwNn9lT0MS6BiZUYLz8c0piX+SqjcrhNC3e49EIE5xySrLY08hxCgylTEXD5DicjkfmDoyjkKdT2evUZqdggZh+nj2+2a1Y
# DATA D3ie3gZjiV+lVnoanzUysHgPHlw3eoWeMdZAwN2NKV1MrW4CLYV7Nvm4Hq8+ZW/SdwrG4MHHJbpBMKh1qUx1z1LLpbFh1JGJUFRZ
# DATA GgFL4SyWqskUpKrHwZg3ImJmrj1XdmkyHMekIdHZiUaj5r+ksTNV9GzKHsJ0vqGSYHIKIu4m7W2lPPiigzCuYLZKoznVS9RjGIkO
# DATA XbGw8WSnLTNTGc8k/6uEAQET9qENtS7/JqcmnHamNIuNcIkdIV9zfvZA2MSRVR1ibDuXdcdVkz40xjgWFqwUtQbWBUUnK/Xq16qS
# DATA D1i+jQJ11lqTcg2q2xRVW31c2VtNKh7lyYIcf3yGV4JVeZRUPfS6iPqnIsU81bUgUTiIylDlVCO164sOnRaMzXvZs92mNCFTXKQq
# DATA y5iON0zZMZPmoJyknixRpk5l0wErKr6DSGOXXEZNdCqp4w6gIIAjM/f5EKKB2VK6AvJc6GPxWHVvPo6wvpPmNptcwcUxrC2G75Lg
# DATA GgpEhcLjUguUH4UrKRucM8Jpd/PWNkVIuFrCPWoIjy7TXkcW6KZSpxQxR5pZB9WJViKKfEsb7hSZPUxvlQvEg6ax+J44FJ4s2Lcm
# DATA Z6gwUJ+KocIFTikTiEo8kBVLocyyLnw2VT2vaL5UK928w+Ndx9OADx9SmfKleOy5hV35sIJMJvU3aJU3JHU75xjhRAPWKHR5RqkP
# DATA zpnea2a7Mi9FGPZRa+p3Ndsop65iYQ+Amc67jVnfnq4Ayiey1qaH2iqCKl3gpu2SO9/TFbKpNjTmLqqTu9GDR3B0nnjgmZK9epDc
# DATA 8QAtmCni7xb3ZUeCt9AhTnR8Wumn6jDUmrnCHNCjmJrEZJMsikG6SzYyYqxTyfYIpYYIiqwy33S6wyUHNoaTzPa16Apa5ZYeoWrz
# DATA Iu8RvGg1rE8h/UjohLbE2DaRtP1jUuux6t6P88Siyudp/4tER3S5GKksiiJBmfo50vKlMoeVNOytuK6l4CbrXMqzwoDxIbmic4Se
# DATA +ybLHW2c2qkXCR5dBAHDSdSsqajApScdmDNm4l9B3ZXJYZzE17FJiqA9hwWo59ky4MQoVpNhktPYKdGJQnXsprZhAIqXmfmadVrd
# DATA NoXJUsMszqWyraCF2LzVFSOZjlpT9K+IB5E6YOfnxpmYqkUlXbRapovdqHxbDZsSFZ4OVOBcVc052zJasZ2nBTRCCfgMPkoDx0XN
# DATA hCzOHSwWZc6CuEOwukeOboon6+P3pKLu5tECA21gXYx5QsIknd/SCdCiQm0cfeOSczA3K5OHM7Orug5JljdXWJfOTIkpUxGANQJj
# DATA 2ORShbTOYtKB3JTQ9VaHVenIlHjNG8TisSGV1Ri9KJIMcerQnpXUKBE+T2JIQ9QbJZHTHPkjf5i6d4EBNAkgJABnwe2Eco5SEy6Q
# DATA EZy6CVIyRflQpVTdLSfGC0vJVYqzx8v3zTpZVRXR1mzaOFeZiyh/3MreUM7VKh33scknz+ypQuYqT3BPrTnsTCeySipNmfPYklhu
# DATA gBDrPM1UbeAKCw4MMgAcdPyPEy2nUdHQeoNKnnkmSoc6jpwpfkgx14LtK4EShC0mj0DEVQmEQA1T8/QhSxcnWNde6LZq/OrNLf9F
# DATA MIfVatbrPc72udKlTS3nnj4nQYXN5ksduxPj2UqeIXMY0xATqg8oxqS56WKkXTJONWtJHwG+phXjYezmL2rHuh2/VNOkUkuNZs0/
# DATA Sv3TJWgX1BDW+pgqi5X853zNB2ttubpz7IyIpGKWX1b2IJVVW1LFEg5VWDqjAbSisskwhSFKQp0Sr4YoCqbdqkprgEQUsjiu9gGt
# DATA f1eHEdDjY7MYV7BnqRzgVwe4smSyHC+CacyFcjhjbqVSlOMAUOU81Lks9EnQ1M1rIlZWPO+2o0cABO4eUMGOvFNIcUNELTnqTJRb
# DATA nV+jKDppuGDBY9kPZbmR4qMPMmo9x9qt8Bawlokl6r1cQqScD5Grmdjnp9E2TEnrS53LExwsaZObQgmjOW5fzpFUGWPuoS1TY6fR
# DATA quEdXynM70h07ANTafwp5lobrXP9NSrfNkdP8G7SED2NFKKOlRMjnMZgVQ1n61bfpOPpchpW9fs5TXBszqKuFkun7D8aUkby9JlM
# DATA stWs8usVOtFBD/kiLyt+s66YphZgah6s3ClPt3PtSOEx04ePSRsLitQ9XchaH4IPQEbp8l1yqjTQRS30KW65vkgKtRQCw4zYrmO7
# DATA /ty7RF/tg+364g3PunhjzRUpKqHIuo4ocjRvzvhQHgfta/i2BKkNnXxBmulrkZZYpmQlRqY0JeceDsljLrxnZN0NP3zGkM0GzxRF
# DATA MWVw7eoXuZss5MhUcY46ZX/Y5zec8h+UE6bPVa4WbFGJ12au+tAFFS3QxVtIQ6dzv3bulNpTj0AB8qQ28iRYIXj5S+eiK8fhhnNF
# DATA eQrkJoUOnoMlF8lZscCUXZtLX3JZl3WzjfjxHnP3ErNzjA0iyuAv1XQEFNjdeYQA9B9IlUIsHDVL5ok+ji3pq+aSIsQsAstZpfhC
# DATA hMeG8BorT25ooSGAZkHTmIjOBvJtPtUhS0VhgB4uA0u6KdLFEuaP5KFaTJdYTVGnC3r6HIGk/ypjQ+eL8wvukb1ihHk5hG3I7scD
# DATA L8afzlqTqF4Ls98IGs6eJ/Zk+RDXXBkkLh2VjKcA9TSgc1WZzoHAdy5cWuRpyDM0tJpUqS1DRtetdbcSD68MigfJyWQghlepCoGp
# DATA vsjNqcH0isC0SJ11SRvMlcUE2nlzy/fxwZNI3XU3WmKxJi9/l9zDewF7kmMbVV1M5c1tKRPXnZtA6IbrDcrsNCIrEqTULMYL9a7e
# DATA UB4mo74c0tIqBV/PBBF7Kf45O+eWakJJ9rZnn/mwSrWDQLXfsNTTnJKOp9QlIT4tyJkifVTuplPSnyalLpokEged2SFPZH+dmj4c
# DATA wCT1lRwPQKb3xf7Jvn9w6h8d+1/tnpzsHp197T8/PvHhgf/y5Pjzk90XVf/smL7v/+Rs/+jMf7l/8uLg7Gz/mf/Z197uy5eHB3u7
# DATA nx3u+4e7X+G9UD/Z23955n/1xf6Rf4zdf3Vwuu+fnu3iCwdH/lcnB2cHR59Th3vHL78+Ofj8izPvi+PDZ/sndP3WExidXvRf7p6c
# DATA HeyfIhxfHjzbt2HyN3ZPAewN/6uDsy+OX51p4L3j59DJ1/6PD46eVf39A+po/ycvT/ZPTwEA6PvgBUC8Dw8PjvYOXz0DWKr+Z9DD
# DATA 0fGZf3gAM4NmZ8dVRI1qq3pHYKD/F/sne1/A193PDg4PAF94Z9jzg7MjGIJwt8uQ77063D3xXr46eXl8uo/CFFEInQDCTw5Of+zD
# DATA DASxf/pqV3cE2IU+Xuwe7e3jWNacPVgmnK7/9fErlBYw78NnDlIQUfv+s/3n+3tnB1/uV7ElDHP66sW+4Pv0DDr1dg8P/aP9PYB3
# DATA 9+Rr/3T/5MuDPcLDyf7L3YMTxNLe8ckJ9nJ8hCTUrfHRAx1QO1T57sgujpB69r9E2nh1dIhYONn/01cwT6QQ36UQ7Hv385N9QrJF
# DATA D95XBwAUrpwmCp+JokqvwANDFF8DeR37L46fHTzHJRGi2Ts++nL/61PPxgjg2JDr7mfHiJTPAJADggcgQAzhmj3bfbH7+f6pRRU4
# DATA pieXHlf905f7ewf4AZ4DLcLiHzKajk5hrris8IN04u/C+mIPSJi8ht4r2ARIfEeKaGBs/M0GtmzGXiVI//D4FKnPe7Z7tusTxPD3
# DATA s31sfbJ/BIii/bW7t/fqBPYatsA3AJrTV7D7Do54NXC+tL0PTp55aoMRzT7fPTh8dZInOhz5GFCIXRLxWSvBLU4rVQ8X3z94DkPt
# DATA fSHL5jvb+Gv/C1iKz/ah2e6zLw9oK8o4AOSB4ARmRz0IHpHyejU2IPHyD019pytHlIzUihxWp09CYbOxQ8LmyIYu3MJ52uKEGMai
# DATA /YxTLGjBh5e4qrLkxgvn5QNynGDuoXIY37AVtCRzj4wb1o6lp+BGHR7COqXjlM/84uGmN3QbROah33SYpWOskkBFo1n5QJU7uU7G
# DATA FuwFfjnH7FXJyM6ZMHMYxUWEOdae5QqR6ZQIrOoAYt4tbAvkR8tZeIPiF3wt1S5hgDP/ztSpg69Rih2BOir9Zzr8KFcTyc2RM/sO
# DATA Bq6kTTdOSXhNgLykQ6sZiOJUgnfLLHdIuCphtWzBxaQww/OKwjE6U1hCqsnCc6+kZSUnVveS88UY1rXL1u3TOjiZmbMIZ5JKWMWM
# DATA +0B8yUYvVafitF6vUkcPyCTKghFODOHVb0/0xaILOYJDGWfW6Qu+dAbjlaoG+/jWI2VKnOFW8Ue33jL1RF1kV+QMIqVaFdEjG2cj
# DATA NFdXjtmIxSsPZyn5NthJpQoejZa6qC3OZoTaJuDkh4hIeleVy7PmXsroJJl0O5wn8QgDb4GuHSWxldqPchfN/xCL+/3I939Ir6fq
# DATA FOaP0MRLMtU9wWEv8La+ZdpZ1mThO7cye8miOPj8GE03yB6viFeVSbJi8Jt8m7lXdo8KV1YtlNrqvM309E1bVxiIUoe0lNkJ2wdW
# DATA js11pWgh/1fK1lP7fmLuRznJDbsZeXl9CXC5Tl3yjbp0GsePM37kDnu6Nx1NXZUVaFOuTm93Ey0f7Ntz6r8ZLLIxBxSNWTGx/8Or
# DATA xWKWbT95cnNzU7ucLmvp/PKJygR68iM6wpeRIeBUoMFaL8wdKUjC15JTwX50Cc/TKZb0wgtOghkmNcHcdH6GVY8xDMxFiwwp33Z8
# DATA j5vS03c63hpEcSlv97r5ZKGkI8sQXTqGb/Xm7ExV8b7YCz63KQ/6iIcq1MFUjnfMmHud2FWtKhQH/oa6yotcZnxOLg6iTMPAMUZg
# DATA 4texp6NgkU4Q5yt4uKD8bWZ5w6W8pxSYo5uetClHkpcUDLUThvFiIVlP5ryuuoDpKdGAPn7QUoalDrDmi8x9nUM6opEwFQPi0lvM
# DATA LBFPtrkpQd3vF88rlFWHth9sTb5+jSKQWA2Kq6Epbmh0oQ2TTmFd7W7dCPJc5za49IlE71wvyZoM/iAWp95HdAM0YMJ7cDd87w//
# DATA /if5BzbIwd5+bRL9Hseow79uu01/4V/+b6PdaqjP8nuv2e59z69/FwhYonIFQ/47Xf/v+7sL5/J0fRTL807iyTTAWJCc0OajzlxE
# DATA lN2h43SxAN6L2dzTeCznwCKU05TtRj5w6uWGtMtpJDWuiJdstmr1TQxjPjVnXZSWzJfmUskJVmHkyg652bJGgYufzFlcvdaVs1BU
# DATA LWeSqvYChmjW6trbJ6fUsH9+H8ZG1RSUwQVdBmT6SG+mYJnv7R+hovIZKGyYg52Ow5OzPaV+E0pUmfvw1pTkU0BzEA1gNjktX509
# DATA f3n4VIIglBUJkh8Q92Sq7sC8nIsr+QyTUDY5CUWPgmYb3SShrqaiu3wQ02rRQPa8UvNnQLd9xawvQXNYDmuAxCdztSZPhkH4Gjqv
# DATA 3t8KFhITeh9qNqXCogVNfnJ2ePoEl2sT0SGxGDzfQ7diknMXS/Az2cihm3tHst/dpHfLW7V6rV5RqFYEVgP7KjP0RYu6t2+VX3BI
# DATA jmkgRtPl38n+x3spMYGqFv40+7fh/816p9dz+X+j3mx2/sD/v4t/Tz72T5ZUElAVNwerklMoiDWBvUe1ZI/5Akpd/+MqABM3w6K/
# DATA 6LsK8XgXHTAA1vrxE6+Efhk+l1V6SgnJC3+U+TtKTy6XkFVsj7JSRT0O57cz0D7zTfhn0+yt/3KeZJNgb8z1Wfibf2e/+ARM5Seg
# DATA xhI/GoBVj4XznvzxjJo+CelN02M0hHfL5Yq/8yP/refDP0zu5U/4j1vJDenQ9Igid2Ue+NMa9yph509r3PunNTBvkkW5VCtVzusX
# DATA /qef+vWK/6Mdv+d/anWN/4IomIHlsU1usPIj5yAvbc4uS5UaQ/LyslJ2exbgxXV4usC0tW1KEQaboBZPr2voYf5s93R/8OrkEItj
# DATA vNn2m9V7+jgDSyNdLl7gpX3Ztt+oD2C7gqEB4jH3qMWPnL7uqrB6YNbEk4BnC6OW14FTqWUxWn0vAzTAamBAlUv8bqmC6Cyxu6/k
# DATA 31XMKHf+NrF/uon9qf5ZHJpTckMa4inLmla45R3Y2QtQMgwS0ay+odf25/N0Xi49E2Ypp/LGqkQuVmPAaxlp69z69jxKqnfvrlJG
# DATA mqMCyXtXcfiaOpV85YyH8N/eeU+esHKiRBYHwCP/9E8PTWU+MO6pwETAuaR0FIRynLlSjq5tAp2pECurLfBSOgf96ZgK7pEDE8x5
# DATA rGWc4EU4VNqZ9zYJRFNf/in2hadjIry/1pcrtfxJIioLZ1pxGjTY5XK1jS6UUpPdZoZ5od7ETcVILzXrzW6932g06y0gn0E8DwbB
# DATA GO36gc6pHFAp+dK2tU4CCyE1W062/VKjX29FwXCrGYxao2aj22w16+3WVqdX77U69eZWd9TrNRpb4VY3HG4NW9FWI66HzX4n6EdB
# DATA XO8NS4am1MlZ1TsQ97lD1qV2GPWao2gU96K4U4fXg07Uj7thGDSaW81wq9ndGoVBdxj0+r32VlgfAkSdVj3u91ph1Il6JXeblMJR
# DATA 0On0wu5w2B/F7WgU9vvNKGhFva1GozFq9IJGP+o2olELJ9McbbVanV4TZrM1agbNIOhY/V3wx7uqd6fYXca3tu/g0YRljEzvT06P
# DATA j2oZsQeg3jL9XvXLg6p/TUxxcTuLsWyGv7Oz45eGSJaLEvCx69oiZa4CzHMbGqshkH7sAZiH10Ly3n8BD2ErXwXNTheYF9d7LTNU
# DATA PHalUouSyziDHX8Vv8ENpMozq3v34ugwBi0wU7DOggUOeH5RVQF0oKi7ipBIMvK5of9Hf6Qnw7DhhLiabgkffrQ7Bx21lmT0V6Ch
# DATA B9IBlbSYhtgD8AJ59tkS/UXwFn9Qk3AIFIE6zyEaoa5cAKhXhBKBo2L4Fnp0yoxSLF6KacHUpoYlufUwhTg5hyaAjfNarYbDVH3+
# DATA zoBohhePs/hRwPFY/JpwU37tqXdnrc4YVAOFNYN7B+UfIcp5mJL/l3/pf0Q/1yjCkX0Fqn659Aa2fWO7BFOToagJD87YGN5i+Zwd
# DATA XzCP5kJZ+kFDqNwFM6CEjLrbVvg0aNzJ0eMkCDU9Vh3xuPvy5eB0f+9k/0zTKQG3Cd3gBDavGyVNq844YTJDx35uqGcx/55cl0tB
# DATA nG3CiJuX4aREq1PlWdXAsgmI+kCwNpoV1S29CDJxsQtWy1lwWc61bjSrfnOr4q6R4AfTv4JF+Vw6kankOsCXq2ocKlZUrlxUzBYv
# DATA LRejLcTmnRdkt9NQ10z3s2kwy67SRVmxSrX4jAva2bhaYLlhRGdY+8FfLOP57Ulw82qKYa/yxun+4f7eGbccUFDn+cnxC9tTOWDZ
# DATA X5POvqKsFm7PT3aUQrDhLAQXSdwhIX4KOgS/X5sEs/KCeFvNDKqQZ227Gd5lDrR7fl4KokkyhaUiChjwN9xhJW2UDmB1MIcu060K
# DATA Hl1c2IwBtweBWINtVsbRQFskrpL7tXFRqVj6iNEfyiWAdDSWS4wxhh3eCsqN6mHwgQ4DI2/xH7nZQaaVkgjhhoWcLwbLJX/DhwgJ
# DATA fl7M058G04EqqYw/XWPoWTeGj/rhhZFBhCocoKhT9cIA2Qz+ME/Hsf02zi65HMC2pHJxoDgu8YzyKmblCc/YJgFLItg/J9MhRuJg
# DATA K9n0sUoC52EwxTgN3RGSxOMou7A4cYznmoHpEl4dns9vy4Ls+LoXFjpMPyBEbXICIcpfS/4n5oWnuS6V/DYUopuCZmwNtG01YTjw
# DATA uUDE6HrqUOJH1DVMgr7lICY6Ka0jQkqMw9qJ3Oqpzhx+KuRn4DenY+5hCSVhCSFe1Di9nydwm0Km8IMGZSuYPb7zg6Z/fILZK59h
# DATA mDJCPjeYpRml7xFBMhep8juVPPLVWDtaL/y0Zijk4lMNDIg2phb8pKdMjCcknahmTa0CDBevDeNHH8FWIRYdDYIFwsTSg75d1FSR
# DATA gnJYqbjLJ0PXMJ1fejID048B/hjYI9PaQk8PratWMgQDaF84VLqCqSTC9XXHX5250BZyBiRO/oT7AP7ke8woaBpjv6jXqC17jvUK
# DATA 4btM/6JykX8RJnav/PkPQmw/eKuGMOtU2ih9En4C/63UfpqCdlOqlip3TIobP3hLRHK38R9WZi8mFDIdxTY+uz2ILC6UYzOIfGAr
# DATA CGol5yEo2Iw5rljKv6J3tKvQQu81fvXTmvA/GA21MPNEP6iB1XcJSuAaypCxqZrPNFXsNLP114JpSjOZan7IomnoqUgjENiXCLLF
# DATA v4nDWY8fpGYM8i45Qh1rkODFIuBpfGusIIqcsVbfuPPWf7NQIRsJtYsi2epI04q1wSlFK72p4H/O+SfU01n5tn7LQcYUeS7aHLZL
# DATA oguj4a9SPnV1Ucl1Y2i5qCuRiqiQ7yvJuNLxeVjgY3Lpu0BxQqWIQaImKL3Ql4Yun7wFJJA7gzgTuctbZoaD4w4VTlLVTk6e9LY1
# DATA +TuX9RYKg4qjRpCKz7ZCkQKherDer/HwlSJ+IKuJVh2ZVNxx0f4RYqO8NeQ/ej1skVO87cTzOY6esyQzQs+GkpECM0dgEAEXT9dv
# DATA Yt2ZNu7wXG7xC9IghyjTA8uU8jkbuGT/XZDDwliaFrVq6OA/+MZF0c4t+I02HmPvYY4oMhKDKhrleUkJn0vb/JN0K4LFL+U3212O
# DATA Yu+KDfCcPYYh2rJtgCubNphfXp83ef8AtDGYDZdXi9Kq1jqxXXMP6mi6NUl0sCHFU4b7ZkqZcAMs+cGVrAYYcITvIkIH7NAemBE3
# DATA SqvC1Lgm0clTKD8TvIoQy1Ppjoq2DbaquYBUjKrqrRI/6yjUe82d59OVzj968ufnwebPdjf/rL7ZH1x88oMnNUxWJQOPpSx1YyFl
# DATA HSXh4UXMsFpY/tW8bDIjjmC4i7fd9p0akIZRq1BZPwjf2GI8uKFxoAJ1EthFOBFvmwlRSFDCoP6Jeh9p3fxey/5iXCrqUflzRlkt
# DATA fgOLnZ0CQbMLCng8/Iple56DtmH9njdgLJtrBF1Rl5+uuC+gJ6ppXn7yzfyb6ZNL2HTfrKBWsUxx+KreAJRz+lCFIfB/VmfS1Rw7
# DATA u2BRxyWwHun/lNY5zyfO8vyiYN01bMYcyC/6OkmAlXimRlSDIDm+mZaL3PJVJgGYdtHTc3x4UbgMGkweCym/AGB6WMv57nmf8KMV
# DATA z/uHTNaN39h0v5wyWPaNEZpEDen7nxT2SR76pz7iA40hZ8c4UCHpP9VhErdhWaPjvHGBMy6RKi3q6YoYWFUjSaHTi1KbLYGmCvbr
# DATA XYHGw+xc++xyNqTVqRJ2SnpkiyhdLmpYGB94/5fIO+hwtcWdV1lJxhO2ujXCDjHkbr7ioXTUTYssutcrjszL4speK+zUdB1ZVzia
# DATA BCLyWMoB+9B4HAgskKy6DusOh11mwTyLy3kOV0cvGfErCzk5kLSz9SH0vdRqCTlnqnKhJ7mcME0cA4h8VTTZkpQao7RunQywMnXe
# DATA WzlRoq+yYz8xKyI1CquWY4pvoq5JqEjHcY1+kgdWZMUKjn7qm9UnkpJQK1MVvVmbYIbrZYxOgzVtJSyrI6rGr1+1SJZp9FYdG9Y+
# DATA VXEZY4kWK80Bq9FgWZoaOrt00OBNstjDVK4dv/EUtMmaFP2X7ALUoTBjl+PpZVzcf/v8nxgTkjF2PBgHt0g2s9vvNv+n3ew0Orn8
# DATA n2aj3vpD/s93kv/50ZNlNn8yTKZP4um1P7tdXKXTlrexsfGCb6TzuRytoRM+iZ9ZBg0phOqgCBk1uG+epeFrrJ0Ee7IG3XmqjOj8
# DATA kpie+o7J7OrzaDpBXqG+/jTDW7T5c5pxSRMca5wMVVHSl/BVNZnrPrPbTH3EygvqMzoXPQ8eUkwUtAnghwtktsAFy9hTeTBAHjgY
# DATA oJ5IV2sD+wJoUTOr6GHwzo+JVFix8xCNEePruU0mAWZNUuJqFg+QOXmeF8VYR3c2iyMVwQarFnOpbirbympLMsUSVRuAUh5bViCC
# DATA ju8BO+TAL4jtMv4IPVYq2xfYlQp2++p3ulrUirvi2umXSGcH0UVsnlqtB2kMPHMVpnOZG+pD1tT4inS00xKJ6V6s7xkrUq32/BZk
# DATA 17Z/T/fkZXHGqOG3rFxxbGeeFi+EWhukiazMHsmVBdFBJCTXWhTHM/wgrSs6ZqTuQEuUeS6JS/wzBgbfglSg0QEkMz1pcF6CPUgk
# DATA WEJHlMyz4KE9bUCfeUIFRAQIWsDzC8davkbXVmy1YgD5Z4Tv/MICq2B1qKEsD4lK/oW7wUg/UA6niUyj0vaK0sqtz0ucjWTPMv/E
# DATA mqIzA9LNAf6yOMEp2prFIJoXWSkH+/f9U8EF3WCPVb7kzCEnW2RcEBgzioixZE8lszqKw3Ewt8o4DONxelNbceWqrBAHm+wFWUHk
# DATA /aROuCzpNaRH24UWCG/zUp5KnJ/zyBtReel0OXsM5pyJWWRMHayj4H+N2X3bmRmitjedoeliiB8i7FIU45IywBaRR5ijPh+ks4X0
# DATA 7U5E0bHd7OJcdVZA8Gsa5ifqeP2EdYHeDaIJlFY1r4S8tCJ2ytAZyWDsrDSj5d7cBH2UP/zFMonBIJJM1YpixZTBF2WrTP3CBgNF
# DATA c22cBhFyzILRAK94NAFG+hg6A+HJAOttGJXZayv5xGSXcK4gBrVwb+4cpdNYpjWSYvjUUk7Ey2sGznEAm5SnLw95vfaI2IUM6JdD
# DATA alkiMfj2ziYIFwQ+DkON+UWYao0nWROpUZOmzPXc17fzTiXyMhprDRkOOjQfN0INTwqCXjWIkjkuYKmyGkXxP35kXxI/5OAhdaYS
# DATA lqvF/Z5PsOgx98sHNvk1OZq7pGLnecy/wN9FqFxc2HgOppJdp7QS9umtU0v4qeglDnsiJOZ2oJDo2VyQLd+fg9WmZD6a0gMllcuo
# DATA lVX1raacyLzT2KpLvxGY5nRQaIfreE1S2COo+pYRJmlPLW+u6Ex+vtEPdRcW93F2KkOwbo/CJiLg3L1KREU1Q1Ev+dANSewPYMgr
# DATA CfAzapDSMVE1fufx+djMeFwOhRKw0oC9s06W0yl5sNiKXtPqizgYL67sX7DJEnckiqcjutyndEWtbmXFQ6IvgapwveVhnsy+BRCU
# DATA kjBV4z80/HAeB69NzjgufjYGBbHcFMYdYFnYL5FixV2yt3t0fHSwt3s4ONz9+vjV2eDo+Gxwsr/77OuSYpRy4HmwnGLRrPI8TRdV
# DATA c/zN5psWiyQ7DJURsD3kpdrlOB2W9Yu4hzY/LlVcMch3QdWwhgPZX2X4EmdhMIvNm0jq89LmN9HbRvsO/nxS4rTbGvuIZfRakg2y
# DATA 2wke5S5X+ALOhX4AjIt/vEcKVB5gmoIXPO0Bs/OfYJpn+Ho5y54AFeA1J5vsxSjBIw1e/m0x6WqT1wjSJI3inXraw5MM/CDbQd6B
# DATA AgnMm0H6mr5WHMKSjjhakdeDDJCqHXIyihqV1S8qOrKJjiw0TGv4nzbYm1fxm/PtLSt8TfMAuKzX82QiCp3QCRUAsbFqy1IwxXcF
# DATA PvaDS0KYqjNNN6/QzTGmUDLVRAFj79pSpMmmJ/rGheD1MFazJNopstthmLRc4p9J/8wf5CtpTcS8zqcKQHGlI0n4Gp6KWfO6pbms
# DATA 7LyDoy93Dw+eDfaOX7w8Pto/OpPRLO/GDvkUygQvcFC6yRk0rNKFhss0LiR39zER/X0gvTo63X2+P3i2//Lw+OsXa0Cy+syhGGuV
# DATA RgGHzyiuXcQJbJBgZQkmlAAF9kXZZQQl0Ry+qc3VYWDkAVt3Z/Df7t2fISf4pobCx+EHRYaLYhGS9uWX9oIoukUVpDaka/426f7O
# DATA zevZtFTUgb5kcoXPcAUN/hX7K1cubG3W4GhFqcV94VnCgnrBpYd9CFs/S34W+z/yt/yP/Ua92VZ/bAybzu9d5cP9z3f3vga6O3p+
# DATA 8Png7PgYWP/J5/sltVHUTsVYs1HqeRfoZ0lGALPMNr+LknOJd37MOT2OqPdCCwagYbzp2RBEWXFPfg3Iu1Kbk6gofcyrmRMR3IOD
# DATA 9pwQXkfYJ/ufH5yenXxtramBtYamEKgq4lMjBabMY1W4fcDnmzFvRSk+thvJdOXar+i0JEtBvEQUmmNfjMUxXpjgOtsCuUk5qiZ1
# DATA aXGwLH4u6nOhqc+AU7oY+xbpfZejwArwaQmzq3mK3/f3eAhzJ1UyFVToQM0iTWv+LjPuiGs5YaWYbCElTYKp9KW8Q1UfvTKsrlcl
# DATA s5ov8EIfAFc/ta54yhYpGqrat+GZfGxLdbVdm8w1K6S6CpjIpD+mJFZlhsGzabpJBWFmeGVurH8DODcJEUuVjbu5ydm++JnJkoDQ
# DATA 1a7yiq/xxlkOH2kTLSezrKxfBfE+xTI4gyALk2SHrAN+lT1QA2WfvaXVk1MtsBWsr7gfVBm3snhMLb79xHKfFuVEGu9RTjg6pHW3
# DATA ApRKGnCGIrbqOsg0gyWJeZlM35DhV6pUClRG072z8V2+up4Jr3iCHsVKV7fNKh85PX51sre/jnUanqLX+5MdCtWCXiWaUxANFvGb
# DATA RRkep6jP7GBwdXNLepjhBelzSnU6X6SvYykbS5+Iw2AUL0KrZ14qlc7//Jtso/T27mn14hP4WrUGZlfsx+Qw4tehn9Knue/n5jsz
# DATA aNqONPp9NvYa98ej7W+Ezer/DD21VXHTWh5bByRA5Lnt+cryQFnubr2v7vV4e0W74BEu6d/JC30h+pQgQKyOdQ5PnvsKOSPRr3Fb
# DATA rhgpZr/iyfJVhlDJKXHWMOq1Hd6Z6VyXG2Ffh5guWcHGyXk9Vjwfj1AXrcdqB2tIlRLOUuge/ew+6043clZiTWdGW5ShzVa7Z3hU
# DATA 4ySOWJO/IYomc1QUd3tFzRu/CHKJC6xN+ikglbKGELZE7YnmOPyLdlxVPlwd5VUWq8pi1nOxg8ToLVk+AYue9dvy4Qm96XL1eZH5
# DATA UpbflVlrsfu5bc88Vvf7bHfvx69eDl7unn1RquTAK7C+19jb0j68grZlaiqqoTaz9TzLJbZmN1kVKDSunZdXoBDRmPCRxfO3JTqp
# DATA tm0vrEre21ah4BoFjflXXvK8C7WEA6hejFDEX/0/8mHgXu9uzU4Ut7uMxDk9auagwIMOlmDlUGWDvbUUzG2iQcN/UDFjl+82z/Cu
# DATA Iuz+ms2GC1X+wuWNvI1juvQOYPtZMisb+Krc1RoFIE9hazHmf7TDI5wr9F48RjkQrQCrT36+/2zw7NXJwdHng92TvS8OvsyrCAV+
# DATA FNtL5DYmnCjzxHAp9vD7nwFH2VelDVaRxcwKy3MCi6OeKoUChcYu2Gz36lZkpRfBr+bm8lTCGTMVzFgql979v+//5t0v3v/V+799
# DATA 90v/3T+/+82737771btf8cdfv/+P8OW/vv/5+7+CNv8bP/jtu1/C11+++zX8/Wv8+/5vOQELyUt5pJwolarXKBH2cRxMl7OBMdby
# DATA Dk0n2LOSV4F+nczXWR5oHTKfJr05M5Trqr+us8jhj5TAvGIDIwNRfrmaZW6sI+hvbwGvKNZuVzyvQuOYJYo9e9TS3n78Mdu5lnNt
# DATA u8g7dpezngmXtBpGSbu41yfBQ8fxdMUm57rDypxxzQjLwllOSY/DHHw2uy33NOUesufNTARPuBTKuULlS7M/f8fk9RR48/Imt3Lu
# DATA 6ddJIY2nj3NIP+SBrVipHvGUvAJ6JOXMnaKpOwY7Kb87TFLQgy7Rb+X9XO/BFcfRmr3ihBXsDcOUsOMXuXW8VYowS11xltpXRFVA
# DATA OPfNU8+PAisHR6dnu4eH+88EOAqrL/AGrPucvVU1ZQ3Nw7sCZgWdo/LO3W9/eyr5gPjPakYY9GrBIyYDYpamhN6xcVTouv42QSDs
# DATA i8SPme33/f03eLoyWVB1o/k0GD+RaohGGeG8GrocJxnzpS4sc7890ooQgAPIdHX8iVdnBQPYzOhmUXytUOb++ghnvgnwWapv4qQ/
# DATA EBXa2Q9Cgyqf4IJZo4Dq6AhWL/zYwcb9bmiONz47wKs/jk++hs0xeHW6byAsGo/uFtcoezCgYSZ/hn4a3oR6ROV0kQwLkF2hFWC1
# DATA fN147O5xCRyVxyVn5BHMYm54q/IA0NX3uw8pnQGD8q2JyaB3NlUqFOAtpPG0LF+JA+J3AxiNiWbt6hYtne9u/lmw+TM8AWY+Dmqb
# DATA F2/r1Uazd1eqSr7bXDttlIJkDfAYofHy5PhPYAmBYvAeGLOSlG+/4xe4gfkxhXaKExQk6+H35it2cppQV7Fx+kNWXxi+IqfVA1E7
# DATA 1urwUhaNGr5nR+0mDqLu5PJLebyqLYW4uZR8sNI+mdGta3juuoovOOwzF5aAspopc1NRJrC6kuh2+S7wrPbtS7zXgfpZM8J5Xdui
# DATA mOSBAzpO5yrTukGySr0lzeWhjJEL0Rw45pDv2+2Y1tR2DHEnsqPJN7KaIVBi/wClB5BjwM2KWO8q4PcfyBaoFJjpAomlNkmkUxnr
# DATA 1j5Z96ZaPfdF/nb/m1gc0HgF0KoShwAmeWM9n1S+C3Fh8R1ZjG2FUXR28IpQW/okTgN1moaLXHjFMY08Ca3aYAK8vUlYNrKn1DPR
# DATA YxnuXPnV8OhggL7IwSLlbHek3XLO51+p3ud0UdG2Z/EooHvXwGYf4zUCupgh/jJXpVHxKKE59sAOEboOpbYSUFETm8bLxTwYD9QE
# DATA VX8Zz/Kc9M+ZuCPX4s0OMP4+MbGOlsjFk6NBDUfFCkDPbwea41tUobDyiLjz9u/J5JZ0Q3/VmtZNpoCmgWpXcD7D5sJKsphXPtop
# DATA ChDk0FK8ZmR/06KZgKFyylnOeykDJFa7cXuIogzrrKwaiwvIMcFNY9ysOvlyAhk3OktUSW7EL6065g5aEtRGQ05tdFEgD13PmwLW
# DATA 2uGgfkub/COFCye4YYsGTYvbKx4/X1ljEiMtdFMWA66dhsspU59RCJx9cq/IrbIiYFPZzaBIaRKpW1lZFfXCg6qSZHS7fhfi2Xkn
# DATA xkrHy5nWrMBEy/SX4TIZR/xttuSsVKr4rBtQpi5ShozkjC5S5LGjR1qNC2NQ7pjePxiuj2VU159rMmXd3F8DReFrq6FX7meVUKRS
# DATA RFm3PldWxEWhBXF+n/Vw4a1mT8nh1R1LD+Iz+EWnTCTPZy0w+9NrhgSDq8C5pL0a5d7mNkrOSwdYH5x9dOZt+bH4AEuhF58uMDwZ
# DATA 0M2LB2dfK49+QSYY8ImBBId9DXhZsnuOMFoDkk6+PovxVmNJ8ZFkdZtfrImTWzFyjiPzeAXAIPn8rsA8FLV/PDTs8NEAfbRjw/fY
# DATA xXh2vPdjWIkvjw9fvdh/zIIoZdzY2Hjw+1SRcvG4lo0hsyfTwyasqOSeXVMSs2qfTnKkqzI4CqWAqB6qF89dxg+T/Nqfw33Z5xW0
# DATA arN6R0X2pFQgYR6IdyR04nxxW0B6ALPMjaSUSTJW75TNvCpFQY1icaY7rlp4KV52DcJHDEPxWucUFxXX0G8XpouukbwUhAONaPuB
# DATA SayH323HMFX9FenrNJOz8UpGOzL9/pAgpd1c5yWwo33lBWOhVvDhahnHsan+wPZ99db8e9WXomXXL9+jNzmDFC+jrcRV/TIaKVUs
# DATA yRJXHJWueFM/oIlxn1aXKy+7WilaTQUJ/kpLvT/RX7dao77+LswrR60uD1uxkp0UAnfXbf8eFF+1eSw/xmP0zlWdU2mRH6jpfbDO
# DATA +d3pm0UnzFYamti8UU/zQaXiKIhmROpMkveoqJHdWKIl0pPn4U2DA5IfgwGpGYMByvHBQI5xU9WGOR1q4QoOtd355RJDOS/pSTmK
# DATA tQjbGQyAlwwGFetNDHoOAnmlDIhE8LDQLig2Oy+JXcvtJ5HlUVvzrn2GJLxKEck75485HnJxf7ecqbBp8qsCqqm3U6KCTwMsVqjc
# DATA u3MqHC0d0R/sSiU5OhyeGMplVlOJENJ9jkZXsyToJV5Ffl8H4rz1slCXKjDx5Ef0YyeI/D/vfvHu79/95v3//u5X7/4b5oX8AjNG
# DATA 3v33d79591858UPKZq4ejxFhWDYKZdU/PpUPP45v6dOKZ/30FiY82X+DB1Df/X/vfgtj/9X7v3v3jwLDP8Dgv4a/v/Tf/0f4+N8I
# DATA kn/wMR/Ff/dP8Ms/YILK+/+DUlR+U/Pf/d/v/wpb0K//GWCHZr+Fn6gn+Prr93+L8/r/Kcvl1zizp/67X73/axz43X9//5/f/dP7
# DATA n0Nf/0IZMmrI938rA2LqzH+ivn4Fn37+/v98/zfv//r939WALv4nrP9yFY9nJPKnC7xeljTE7/j+x26r2c3V/2n02o0/1P/5Lv5h
# DATA gbIN8mRLOt7Gtr8RbLWCsD7aakbDUdiOe81ub2s0HHWDaKsVdeN63Gk0wl486o9GQbNf3+pGQRhBs6DXqze2uv0NzH/cIKfxhrqo
# DATA Z0PuU9wwN/dsUDVF+KHV2uptqZzJDQNHu9dv9EYRUEMwjIJ6GI26rWgY1/u9oDtqNuCtftjptPqdaFTvtXvDVtyrx41uPAxa3VEQ
# DATA dTbU7TfUr77qtAiEXr9VAEA3jhtBKwjicBhtDXvDLcBAL46G3WazHza6nWEjitpBo9FtNBpYyiqImu1W0B6F9bC7FW1FLgD2XXtF
# DATA MGx1ep0CIOLesNduB00YZas37MejTtDthv2gGbfaIUw4ajc7rSGsD6zCVn+rHgX9cKvV7wftYavd6A9zQBQU/CoCptGDPViEkmir
# DATA U2/E3eZwBIvS6rWHXSCJbqvTbrVHeMlSVA9G9SbgrNVvACKaI8BVHDUarRZQTBi60DD7GQzpis11kDQ6hdTRbwFl9Outdhx1m0Gn
# DATA M+zV29FWowVoanaDRtjcao2AdLeGXSDcVicGzLSb3XbU7/Ua/TBquZDQPXcDEcJrIGn3O0UoqXcaLZh9s97cCvpbYdAKG0E3bncb
# DATA 3R4sSWcU9/vtLuCnOWwCqLChhvUo7Mb9ehuWC+iqAJBsDQT9biGJRGFcD4fNfmcUjoKwtRV0QtiVQAu9rWG93usOG40YtnKn24zq
# DATA 9WCrvgWkGtZ7veGw1+t3wtxGAVUZQKDjosVQ4B1azQIwYEGawSjegufDRtzsYx23YdBt1mHHjFr1fmOr1Wq0RxFsI1ixMAoasJ0B
# DATA AWG33o2a9a08GPOfDYPpOqpoN9pFMDSjzqg1HMKwnW5Yr/cB+6Nmu9cchY36qN0ebXXCuBf06r0+cK/RsB/0m/3eVnurBStWb3ab
# DATA Lgx0+94ItJwbsKPXQNKEVSyiz06r2QMC3er2us1evdPpRc1oq98cRb1hY9jcajYao/ao02z0R/1+NNwKO/VOewhbGTY00HBjVABJ
# DATA BlbXujVpN7aKiDOGJe6Muv1hK4p6vbDT7wGXHLV7nU4I26cx7HX7o0bQAA7S6CBrjUdb9Xq4FbeDFjDcoL0GikEIzGycXq6BBiit
# DATA X0ipje4QxEanE9eDKB4C3ntbW0Pgm1ErrAfdYbsfNzod4CHDqA6k2o8Be+16N+gMh40wiBt1FxxS+AeSlJksbtft23anaIGiftQA
# DATA xhA24H+wP9uwNdtxpw0U3O3AgsWNCJZi1G904l4URlGzsRX32yDgWr1mI+5HOViUabxm43aarSIYYCX6wwDwPGrAQPBvC5DTQtyH
# DATA bdhNMexdYLFR1AdOG0VbcTzqjjp9EAmj/rDTr+dg4OqlA5Ln63DRKKIS2A3tDrCxfhgCAYb9LrD2Rj3earRhZ9Tb7XDYCXujfrPb
# DATA GdVj2Kmj1lYMfL0V9vAmujwvtc2udcKuDatbyNSbKGRjGDgMuq0waLbCbr8dBbDJet0o7ndg33ZBvre77aDfAmHXBc4XNyNETtjo
# DATA rAdkYO6xXIMaYApFJNuvN4J6HGxtNYJhu91obgG3bUSdBvzQ7wzDBmAESHS4Bfyl0QuDcFTvhl1QQZrA35GK7wEpStHEXksyrSIG
# DATA 12j36x1ARzwMgX67EYjhZiMYtUDYhM3GsAto6wM/BehAUncbwPgQ6rjd6DXrsI/uWSpTwHAdz23VO0VqEnAP2BzNUaPejoN2AFTT
# DATA Q9nWi7a24L914LLtqDcKQL2Je40gam91+sMtWM5wBPgaBsN7QJrdIwxR5+gUymP4v1YEm6kXtGFnbwUxqEzDrSjudDtAzK1R1BwC
# DATA VM1OPWp1oyHstQj2VBDU+0DfYdcFZzFeK4zbW90ittLo94AoQN6CbB02mh0gmzAMga+PQCz16uFoC+QhEMioHTXjYAjcH1q2QCIP
# DATA u/VeK0cvy9HN4HIZzKN1nBbIoUhNG7VAusKW7YSwiYLGqLMFKk8QdBsh8Pz6CNhIuBX1AapmuwEKXdgHVTrc6jRgX3XqeZ2EnUSb
# DATA sBb36ASggRctRh+WGBYDxgqDEcicoAMcowmCrx8A82h1A8BKcxgCm98C1goUHIOq1osaIyCRKFY6gSfAbPDNTkiM9PWaL94lKqw1
# DATA a40+oO/O+94f/n2Q/W8U8H+D+7+7oJ3l7X/Q7f5g///b1v/9DGtFBFNfHbqYS8KblP/F0kHJZLIkjaPqp6MR1UhjevLDFO8RvK/u
# DATA L1/Pqb7F8/k0VV8uf5bM1Ge86GacDNXXJP3diwNfLRfJWNcHDubop9Bf48nM/s4lgzE/4WR37wxvvShymJW858fHZ/snmJxR+mb6
# DATA ff9k/8XR7t6r07PBF/uHL/dPTgdfNr6BZvtHz6jN9334NFjXavdo74vjE7rRnFy1eEJsPtwofzqp/Dm3HHz26ujZ4f7g9ItdYLM7
# DATA JfsWkNIPNire84PD/VNMRynlN3iJ8zxFVcVvtlsi7zQv+s1RE+zLi0vGYsN3tCFLt0eO1aecLNEtLdtbufBty8sZKKfnrkA4s0Ze
# DATA rwOuPNXqGKGlwFGCvzvWMU3IktB8p+WKUaInJAac890ypfB38ZPhR+2xKlW8F7s/GZzsfoWl5btuEQ16hAsOz5q5R7mTZVEZF1vV
# DATA NcTK3FEcAhxlpyKGRIboubriZMiXm1SJwHWZOrmtxOpU3pVtW5MjvtQAM6rVZbnyvkjvwetY3ba87a0tSleiWlPqP+VPtzet0w/4
# DATA /by2eWH/VPm48mlJxUjvPeMg9xcI8xKodHEmzNcf4A0JsbrOQxI1MeyzoKsjy6VNdYiGci9GCR8RWyxnsHmxxjiGVjDCK6UXsR5R
# DATA kgE6sJ4jV44pN7hOUcW7r/qAOrtpoFGlO2sl3bWzjgwD3kmT8NGxuf0K3vqLuB6m6bhsOoVfrZnoUtlAKrTpBJ0sEXZsAuPHahV5
# DATA h4aY0lRmHlnxf+Q37luMZ/pmPlmOUZou4rk5oyS8FouOTJ0wG32tSntfzpPLVGXwfNlDbluLpxFn7wBbfjDH+MDczlQEoVooEofJ
# DATA VB6eb2/iqR7s/4JBwudFJZQRrDI+tLOKUGQ82z3b9UtSQdHeGPhwb3fvi33flgO0QdT3VvOO9gL2W6k85mT9q2n8Zsb3hjiz9OWq
# DATA IrMeOC8WWbpSDhMBZRbeu9Yv5EJGo2PIWME0BAXC5Ue8nHO8PHxWZjbkf8L8SOhTQezQqLydg9Ai5cp5XZakPNwobVTOGxeaLVJx
# DATA KM3udELLPQOAQIFuisX0BsFbLwF37rbxMwxXtXeVqZMcqOopk+BNMllOdhSTNxzywYKb+aPlq/j/grFNpx2wYhjmpCzHwZxqOpgz
# DATA /tahc6RGHiCdwbqXgPgqfpBhsziYmLHoCrwd+ZlOIZRlJtBnw6EdEg7AFeT5I+ClWmeLNPXHmGnjUkle1unrFrhORnkeWJcs4PD4
# DATA A4zeava6W4/BlXS0Mr7M2Drnhj3r486xiEncE29LbMXSHdoibKpYxd+E4Uq6VscdXVcKr56rty4e3FevptlyNqNsVLWjFNylyr++
# DATA hGXo1Ewuvr2sLYbK0W7VaA6yPmhIFlp04bhb7YU7Zqw7JXus0lP0VFWekv2Ga0sKtz5VyCVR1NFO+YY0dj+YebnCVlSp4rmpckoF
# DATA 4FM5K2ljxUjE1TMnRDcvYI3hp9ntX4KGX/lLUTr/kjXOb0DlrMjR0UeIQwe7CBTVzFmRtRYWuViFRiKijNQW2Rx6B5BziXfAw3SB
# DATA PZjqMR8Kt8qZdeHG5KQyd8ywYE52JucOFwquuv9D32mEdKAY9gfCgYXyzG7IlhN3eEcHZAJQdTuQwsRKeAQfY9pax0VxK1iyiCvF
# DATA S0IZsLWqlCWTsomOHHyLq7/NIoxOz+vqTHxaRxc5o7PlcoDnbbHZI5eNSdrjapUe+wyQw+H1Nr5TlobcV1cWJZEmYVcuEvbt9KIr
# DATA /rLVQpIC6xS5agbxZ26RVxCoeRG/up8PuA4XxJPDEPwo5SJquA9KjogRVvPRjhY4GhP3n2de1fb4YvE1rMfpeZUF6csvbXFMrfnI
# DATA SmWl3rzcf4mQu/RuIXelTXGlqPUkr65mnOB9pYA766LTNcSvr9tbIRtgX+Y8h0z9HiIzxaP1SwXJtysd4CayXoFNoHxRVdZYKlV7
# DATA g1pNafRKvjiGlEI0MKypf2aOdMtK4h79+GOZuYJhG8e4W11+fQ7RBd05ficp05xeT4tdtmhFrXUl315VgesiqKL1T4ZxFOW0fkup
# DATA ztmNcmY8ZzvmK/DdY0RWQX8FG8G26MQYxkEjcvCV+J5LNLfOe9sXBQahYwTSNlhv8jnKkRpGlAv5isy/u6646nqho3BXIH1+lshJ
# DATA fPbU1obdtlhFMmRVk6uVr0v2ATpwa5/Df/D4Mu37dPjTnSStfYbrfHBc5r4rhZYDkFTOcFCur7zhIJr7I2TevjvNbEXsKRVQzizT
# DATA LMQ1zIZOwSRweD5dsFOab7MZJBnYBpYJYphcQariIFCx/FheYYPygHTF1kNc7QzmAOLqNr+IWc4RwZ2SiOTuC10O/AzMRqn0q1+s
# DATA Sele7WU0T5ToZexhjZEnJTNOTVce+eab/M+P80DgNeMrJCp4LOVPuqBwsUa4sFAevyFfPc2Mm1SYstQNHTcDbdbtiFY1S2dlxecq
# DATA 67i7fs1h8+qqptXnWqWaRvG8SKaEAQgpuxreQyIlXS5mSzo3YAiz8gAN8zuKdG/WUG6hDJATjg+JgrxXazpK+aARAXMWzA/gl/Kq
# DATA PocNid6q/BEhVB8xYuHvONpC1QdB0G7Dn6JjOZjdT0uO71dtBLnSxeLbmtPxb2ViZGiVzeMsKzPecAOTyo0VFQiqnbquqC1CgwWF
# DATA rtqGi/qQffag6456+VCrhl7yc/aYgPkJR6LYc0gFUbBxTaauXF/axZZ/U0ScEVN4Iy+j8jwB+n6zTf9Frl2vX6hu2H6hB3gEKphe
# DATA xugdtyVZFV9w60la0hw6UlBgEE3paVy/nKNcYqdQe3svrfNWa0e1Mu3MLQu6YIX2UD7Rn2roQOACG6y/VDQ7odid2D/O26UCDU6R
# DATA Sc6A0e4U1Hd1T1/un5weHB+pgbmyR419oo9x9UmvUkiMoxnqtwKzQsvFnFFnWXMfZMK5mOC7gx5jxD2GFdpuYvupIhG8WZsqbajz
# DATA TE4V0DUL7BAOkaEpq+Ks+neNKXI4CWJk/R5LJra9q12RmFBjvJHbqtO8W3J7ranr1jzWhYYFH29LKx1oJi623rbD2+/uFUCO66ty
# DATA d2dtvLJ12wNOskrvYIhR3euE7Ge62GnqS90Vz5NyyCsuALX+j3TxW+4C3bP29ls2CZ/atgwg69n9rKPivEZwqhshqbXaIuwvENkx
# DATA YLbIUkz5bAyvEt/CGv6kyNsyNlXnGk2PMH/pRjYuczQvG6isO94ozvzNm3qdI12mzZo6QI8Ugeakmro4SffLJvA9V3+JpgT2cacj
# DATA p/uUgWu6AcRZ6+49VBhn5QS4aVwU0llbf/HRaLiMp7G67MbL3bq66nPQB6nvdTeo8pOup0GdAdTn/uzDgAVnALkE10tQseL5NRfa
# DATA igLMCIksoGu+VIrzKXEkg116K1fdUD3MXG+SpIQ77KkvOQx0BQPAC7ouLNWIimguTA6TIZFaQfmi/FqXbZ/g/fXjRN9bTwox5hoF
# DATA xGGoHJhKQkLKxM8Ylh8lb3ZKNTHwNjEKksx3rA1UWU9Zv6MzR9ccN3CKPHKYkOLbj3lPO3Habbe9bmqq/astd2/phDTTZ+9VD8VF
# DATA O4Q2hTTR7onxQ+FNzfSkRplpymn0lr7V9vd/cnAKW0K+gQjff/Hy7Ou7e0qsrDz5vr87pbuWrOA3Xt80Ww7HSXZF2yBDWW/2gLpf
# DATA 9CrJCrqbzdMQrBQ8jE/lQxawZeIlMAW+0s9XwSWV2IHFHyRNr2j2vwszup8hAaWo4+4FvInroRDuiy6I/tdlVYX1MXDymg7XF0hw
# DATA muXRZJ7I7RXmHpWPbE5i/a6Qq99EenYqy5jt/2iciw9FefeANJCFSqZdQSUYTo6szSeLeWxtJtvX4Koeaz0ZQiS04Z3XHQ+unaZE
# DATA L+hwPZiWld9L4YF0pmjNLh2A1gHVU8MYQamq9a4HCgbkaxjc25iw9OjWEvx9dHOkqQ+DhxdktfkDpQ1UNQONSKoWQQg0ZEnWlq47
# DATA IGr0uPhVxrn1rmPMr3RiFzzgkgVK66WmkiZkGWi66gHrq/zF0ogZJFaLKw8XwmDa/F/kjEE+9fa7z/9vNDrN3kr+f6P7h/z/7+Lf
# DATA xsbGSYwVqvxsOaMLa+LIqozMOdxSyzpApwAmhEbQOERlY7Qc23fT3pPuT+n6H5CkvxyKPqN/udUf0efqeSf7L49PD86OTw4o050P
# DATA JEkJGPQ3XF6F81qSPhmniwWY9E/MBba6TMzKT/lrm9b3sVpZxumv4HG+73EKGlgRVPkHBbe4cGdc5ub+uapKOKu/5Ieh36HnO49v
# DATA XCSkWvi8Wixm2faTJ5egiyyH6BXXw53kJnHnTNaA+aguGI477+DF7udYfzB3DkL8SNvn9c1+sDni5J+K92x/99nhwRHmwFMMVwVa
# DATA ZmmWUDUlfWuCyf4r/XHJuVZuJRpsLruWfOk/LlHwVxVCz7eaS7Nt3UyBATssGA+wJHeZtxSmk6cLyrhYvelFl/Cx7jWi1xBcft8K
# DATA J+g0bYwC4UMuGHkQ8U2N+biDwqsVfTBdkBpq9ch3FzCcD9yE49y4WrYAOYFFOAsuM1NB9JOV58/ImjZNvNV7FK03Hnk9Qzq/pMCX
# DATA uVaixp3IRZZW7eEb9J6ewxSkWNvIvW+Qiz3atEQ16mwWdK4XcaUgK/ra5fIGpwtHueftyDMwdz7KVrQ6r1zYCwqA54stX15S0TcZ
# DATA KWGndB54a5Z0kIs3g7ln8S7nTyEZgaYDmqVkNeFIdGWwNSs/GGcpUztZoJm4xOD3JMjirJbrdfc6BXswyF5jz8+o+CB6brgDPHtG
# DATA 70FH/k8xQ5l/j7DjeDxyOytewcK5cQK9iw95WoC9i4LiWqqCpbVxMLUeT8Ik4aKGYg7dzXjlc6Vie8bGOvanKGt7zQ2ghWtfdOvn
# DATA WnjOzZcLN5rGL6kjPIT28seoBFdJTA9YFc7l9qHWy7c+tOoIp2a4zq3k+tdNktK1SQrTxThB2boER3X1wx2/nnfknnFpS+UyIKYn
# DATA 2iloGkFESTSg3IP2Hpm7ZMjxsWNpDbX5clo+l4KWWKQPp3dR5RQwceqGwWyBF0DLdPlHjJSojwzKzgTU/Va9agCvOFkoasRsEUFr
# DATA ysNpPz4RR6gelgTWGJ6hgyqOMj3ncTJJFm5uppVhnh8bQLJWkJfEbSOrPkS+D7YR546qm/f4vi2+ZNQJzUozjsya6dwm8Tjio1B4
# DATA GwG8uc3vc8xXxsJahAOWWsqkT6h8vZBeSdVZDLiwoi5k7qRIqaVmWbRy+dzlPF3S/QlqZjCEfeWfelHfnS1jg+mIeY/5C2Tevq0R
# DATA 7d1hYvHH1LkLjrMiunf3wsOyVXqRa3xKWd3XcTwT4PDyA2Cmat/Qb5Yuk99EiNlmfQUXDooVcVpDWra1JDRm7lEF8jtbLzhxw/sy
# DATA uXV/zAAfzE94KfcRWFXVVRfISRL2Edq3xeZXjlM/VdlxOx1aw7L+El/3Hmk7DR2FdJFqhAf1WJ+aiJZfqlgXqGtOjgDgum4/CHmU
# DATA A1uTohrA0KTu3eXMlG5XdNywQAat9D4u3m2q0ukCOGeY23suw7OGpMN8aLPfx+J0npoYkzj3YbqckqXpeCKlgaP3FmxsM7ylBfNh
# DATA Y7xvDgThPSjlzbwWn0rH2JGcopGjD1cdnXD6wYq98hvnd/WPdvSm3y4qyXmiZaagCBgPbp5oe71wZE/sDtjNyPrj+dz19g6h3et7
# DATA w5GuGVDAxR+8BP37vhZvI3gfUbaJEQm2ZaJ4HKNN+xR4ik9FeKuKHc6ACCl1UGrXu7reyurOJ1SHVy9NJaez8ZJ+suM3HhektPSI
# DATA U/2xKGwpy8NqilkTmXWYLsd8fR464ce3SrFNFusWh/sblfZwUQHktwL7ne2d0aayEMNTXT2Ybk1XDDZHKaXKt3Gtf3ARXtsk+pCC
# DATA vix7MK7JVzHtKMt1TXtktVZ5XlaArdeVDfmAL1tJarcsrriE1V1t9IVk9v96zmFdpOH3OMYD9V+avUbL9f/We53eH+q/flf+3y8l
# DATA qqrzAYVzyEVe7HQV2x8VFrDQmcHd5+/N1W251/1b9V+CHfYSTO43a7zBlu9X6rXY9Sf4oDOprXKWi70OO/kyFFZiNN+7Rpru/QeZ
# DATA KTHpajl9Tb63BfDEcTAZRsG2c0TBsvYqWCMjH6FliJQiSP25R474eUGFDBXy5lDVIrgEfpSB7aOUH7m8meZjomRWOrul5VODJ6ow
# DATA C18Gsqroj2FxC9/T/HGTnRTru7CyWeVqTU4y5IoAdILAeSyUx89hjvepk+/+y7tfcm1vVcj7H+DPb9///P1fv/tnoczNd7959/d4
# DATA hf27f8JC4LqSh8CfWQf9cldQy+Wf9pk680zOpz6izPzdgzOgWuMyAyo9jgXIf/PADChxmrTTt8F5idK6L7b9gIg0QAJl0uA58Wdz
# DATA kVAgS0FXcPJNQssZLjAoB+aqPksISk701ELcanrQLEHHG9LMOePDvaccR+GfyRkhuHN8mBywJdj0aXC6UCaZ2lnQ6dxuiTc6JAur
# DATA ofzw4FnAd/+XwivXcyes/+b93xBJYSV3+ITl39//DdWEf/+f4PE/Uvn5f4aX/oWPDBYU0BdisUCkYwhoCQBzU3fKMgEFk6jbRsIJ
# DATA 5hP4cPcgzP8FC8//Bon83d8D1SAsv+Gy+FiWHijFKkyP9e7f/TNM5efw/W/XwkskAxBWTWSBYD/PwX1RnBEm152NrMDSWz3K3eZb
# DATA 2MR3m2CPLN9svsUO72rAuWuXPyvl0rFmyoUxuieIZfW8/Zah1IX/LtRgPExpxYoxYQO6OI+WQJ1Msh6yMeGc731MlqXNjWAhYBl+
# DATA 9e5f3v9dwS7+RalSdO5qzZ3rj0THH0s0rMRXs+dPxJvp6Qs32YHxoVNjRvuLd/8IX375/q99/IMfgMxgdvfyrMcfe3EhNlUA8La0
# DATA 4goAKha4thP6qCJhHzxr2FJ/59Ne+zVNlG+H4J9h7j9/9y/wf794xFoTK6bLXYh/E2yckqlkjbEoMdWT9kNBtPQt8/Tz/8HeuzbH
# DATA kV0Hgv6MX5GkJpyV7EIBINlsdZFFDZpEd2OaBDgAqO4WCNcUqhJEiYWqcmUVQYhChGzZ63FYO7Zn98PsRMzOOna/boTUlqy2pJYi
# DATA 9heQf2F+yZ7Xfd/MKoDs1oxHGk8TlXnzPs4995xzz/OqsV/AAVgR9lms9EanQ6ToK3QkVoLDQJ8zZA4no1O4ErXVJ+3ZZCDklKfw
# DATA jj4l1lcsnXA7BX0kMATnsoDsxQgxccSfCyH+0at/gr///tVXCUD4F1R+5OdUBQQx8Tevvkw+6k8/nh36AdzlekprDRzjShm5MjuD
# DATA AzXZ59eUwUElU7t27calzosgAy7gRxVIIiKgEkhUuArsaXcain1OQR8keVnTl/gqZMYlq76Vdmqt4EeRVf5XYog/l03imipSAyWB
# DATA jeIzAmcmoV6BHibcqxtKoaa7b4teB74RlVlTq4Qz7eNvKYErBwwLvtUCeWhfyUIHtHYlOaFwIohLrOHA2Y+X167RSycqRiaipRKq
# DATA wEqCh36nBBEvHsaeOzRm1pvioWsqzIseSRyCULLpIqhKbEEWLakOVeN/hAIKYgzINM61FeGlEp+qLeg6dNH6xlkBZ2Fg4DkvDqQ+
# DATA qP5sVAi5IGkgrcStvwtFGKCv9plxaAXLZtAcpTjERy7582MrNxmtao47gCN1ypocuXOhXlDvFnQTSqWRVf9HmvWfwUL+FsUHkO9C
# DATA 0RMefQFk5cfEh770QILiK3z1+q+so4gPnasR0RuddrF/dNaWOFlJNGbjTD9ytbZWtUgWk92P15ehUYzuWYL3F7CTTNqByKdlgcs8
# DATA wXTSBPnxLYfZk/WCfC5mJ7UTjnXXlVmtdt8u4wXlWPzqi+jiYd24V/+e5IrfJFhpC0kmPPjtq3+25AakUYVj51wwoF9Ec0enUrMi
# DATA 40NWiY7m/aLdOSxGg9lUnNHTRoPco+gtJrosSmL5FQ+t6RQCFBZg5QlQSQUWF8DgQkNCJGAHwEvEz98R+v8kiQL2F2l0XWoFxUJD
# DATA I2/7ApkY1h+Do/TXWAGNj9OFBqcRUWftxbijfY6dKGKpCVKtk/DqtIo4o74eTUIsDz5WaRuifgjlkAei4XQ0R7hVbR1zck0mGp47
# DATA 1TrUAxWYhNF3F4NG+0Jy+Hp2cHCBw0cERsspSA1/jszh1T/iQbMoqKa5X+GNho6lEmFKLzTM4Ig6luWZsBZmymkHe2p3FN3Xkn4u
# DATA v71yn/kLWPU/MoN9/b/A31/O2WmT0smasp1FQzlVWrcCT/2qQsRsNafFVdRdbf4e/yfcVryTwbb+BWtm+NBegtvQ2mwZytJ7mhBl
# DATA Zo4u+xSbck3+RXuvzUO/ldwbgMTW7xojKGqwC3Kh47GEyd42zhA9p5WW6UU9zKLuYDA6ZR2gD7i6AqW+7R9on1RxXV07OHds+Wru
# DATA 5kTqR4Rw5K0gFwUZeQF3JqrK+I902n6Jp6vs6ClBDT0hWs7IS8G+vPRFaHanWHeET5ASRoV+t12IhE6HRj1VZ+g8vq1F53neq7Fy
# DATA 393Rq1ev3sMZ0d7AOZ91BkTpe3JPES/5obJtTI87qLGQ6DZ2XDTUFY0nLk/Qyaek1qvJRxTKAnT8lZNCeaoXtQzJUvTDilwvRqoI
# DATA Xv9BqtDuUwj2d1p2aqRKqUNl6aIf5OdhBE4m4N9+QyWDqUdqn7p/olqoqJGEI7eAgqpMYLlIgqhSVlTqH4JmImvH0VbgSjFhP+a0
# DATA GHGjIs2TXzjeHdHk/U5FakokVppRc795nZQEtfRwMDrkQgh89SnxgGEGuWDaKQ8SF2WcrXmM05VVguRY0ulSXMBEpFVinGYN8uDC
# DATA otrvRUzzBRa+v/tLEGZg7JY6Rp7dmisXUS6HXOQozhFQLiCcfLMVvNn3xomiVZpHOimkwGStImdsc/zwUuKzbzO8dtp5Wu0zpA2i
# DATA i/VndOzp76MWuatuq2qp/OAWWxapOhdtrHxDL1sGXQX88vesbY4giaVx5k1y/Q+4CzZtR/2SlZrX2jLO/4ehw/pZUI9dZoVHRU+q
# DATA GU+O4pdQD5Tq8WLs7NBnZSQStX5Fd36Ndvlto4NyyHXHU8pyH3BKPRmBW8zt04eMOr0hc/HUiPQhYpemSAHv9ftmGlDas4ji7CTZ
# DATA HzYOZ5i1paT7Ii/tR93UfMjoK6wCTNB1rJ69SmFTtxMasndoSUIRYa80Jp2ocKaMKJgVib7P5njvMjPaPSvgRrPxAu53a5f0OXSq
# DATA Gf0+/P/WVm/eWPPrv6/evLn6B/+/b8j/b2/SGRZ8KOFCyzWwgJFh/E8hMQ6oTcgncIM1wd5Ap1ByHs2m3JbyikAT9BnvDIrFS791
# DATA R+OzNy/q1n8Kk9e/pp3p4pHkqtTbZIAiN2eecZ+hGzNaZmk+8oxWlJh2pGap41+zIf3tlpDDg8x1WYbAKKcYWIWHnW7RbdKlgaxl
# DATA ssFI2hgg1WqpXLLNWpVX7QxJD/2h1zYQAMZrtyUa/CdAA1SsAnBv3B2QJbuovEoeavLAMq+hg0Ynsp70+p2nwxEI1l3WeYDsTGln
# DATA pqOkOB6dakQhIkeIQtLsTGbCAWSEMWL7ho/Z8kSv6slozNjpxCRKAkcCIdf4su8yqgiOq37gb1rG/bPBlYb0y8oscz40FtEqoLfI
# DATA n4n3yD+jIc8tdaJWxtUQ5hbvCWfw/8Bl4Z9RwxYMRCZAdFNx3dqiZX1UOSGV7sjELLvz0WDCI0YZJduBHuP6m8260j5m7KPoVsH6
# DATA 7K98twu4jr36netcgXPWqWLhBjZtdyiBhe01LAdC1+WzkcwU72sjctaM+3A9MbENkufYAhC7ZsDHlNK8M23stjcfbt/fqHGm42kb
# DATA 3xmfWWz4x8nqCNhieWp6dGqTr4G04M17RHfbHH4tgjH/mW6pPwU4wpWU752/Ih+b36IO6XdoX8ZtgWvorwGywZ38N69/zPZ3vH3/
# DATA kv0QyWD/69f/IXUTQbYF1nJVFWg7ThYpPkqbBh8xHSjHgjQTTv+ckl5VfiY/RPCsrVGBxudw10K1rkADHtAVk9NNqKfw2y8CEp9X
# DATA 0+hSAaBFF45AXyZFct1wivHgXoLsGepULFfZHJ6Qtrcm7eOpsKWqAOLI0QjV6oroFELiAvmRBnIViIJPuw+2PnHxSetOdZOdjY/C
# DATA Jvrt/c2dire72/e8/ks1rosTSEQ7oko/RaT7lY2SbCO3kDLuSFgxP6Ze9iM+Ve+9xwaO0sNzgYX9A+A7K3d+Rkv6RfL6L5iooUtu
# DATA 9YLgOJH39z+J/64CBH4ElI7szahA+hV68MIjdnmrWQPcWgUBwhvlywTrd2gnj854PDhru9SO/8G4LLrIO+xUXVKoSbOkbgjJESPU
# DATA IY0KtjRw+30+xwd1fL7d3rm/vfXgczir9AvQa+Pe3vaOfrC1/eH2gwfbn0oyVfsSKucDmh3R6TBjOlbGmnPmraNOmkg9KSERB/VE
# DATA PWHqcOBgeEiQlcVLdyQkyeqIiVK8zNRFae6X7CVIrj6/FncDxAokwOLrhKSXm1syhONWSzsa114E9C4GVQQ55+Yzb81yFQA4gwON
# DATA xR79PjyWonkVofPuAKRLZ2SJ4dFXCvFXtDQfKNC2+z07iXsQXRDq1SxsYsMilwNm1Uvek2GkbweSJtobx+gMyZ3L22HJoSHpmZWl
# DATA dYX0fWxFqCtpnc0TVU0zLqlkoincpOT6k2CRBaaDrskaMAFtxGfEkeiiq2DHKme2woS9WcGEY9OyVrIUdA2vgr7hmd25s5nqzHmq
# DATA 0wUkmv8IFPJnJAGS66AaGz9XAmOIJZkt35kbh79GgrOZpIG02GExmgZBE8BQhxBhC0aq2VDleu2lmgLlXgQSG1P0z0XkORDKiEp8
# DATA xdaIBBgT2hB+zQ7UxmxCXIVc9/+RHAzJl5BEb4olCUXmOs+wjs6w8leKWZpZ7qIn+ynqC3bloXZLlZzL7WO4FqpbnI6nRVLhch3L
# DATA U1saA+yzQAamd/QQ7tmY90Lu3fwRWdGaK1yDhp9w0JHypMeLj3tThA4aOEWyPwLYeYoV48o3M4CCslLj7zFclk9Hk57+DTeJ+Tv3
# DATA dyae4s9s5Ylr6iLG8RXuKIgDf84e8MwgfkQc4TcJbSQIIhK3hKL6678ik9M/l19AdZIxo7Ko1XDuFKuntqkuy0NcwL/+dJZjplf8
# DATA 82jSeXpiyqg4yYXKtkLyFak8adBAvFJUrhgKkGznw+c1VMlK8W47Qc2z/Eye6q5jUWmdKUweI9Mm6Z/UvtPMX+CO7CdPpgfvZN9B
# DATA PDChNtCjRM/g62utxrV/ldpkFMtl56jkrkmvnCUIpajGQ4+u4gtOWIdFAnR7DhlN2k2cPtKQlkZF1dnRoPO0aFGXFfYE6R//UZWQ
# DATA VSFkqq7yTjiAvHJS7cLnAvDxZPTijNXfPA/nkNaTZ/1hr5V2O73eWWr0Lhq2te/cuWKVFW0sH2QucLk7hm/tO0FbsXCirhE9mkge
# DATA FVlT05CaX8B9OBpStjT14ZKbDQsliNnQbMMwtg+yPNkCDfxN2ylMzUr9RY7t2PNdq+CQm1NLUAahxqGPT/tDx+ddHTrBEATKSfYn
# DATA tSfFNcp+PyHz7ZPinay2/ye3AVdrt7MgdaTlDcHrkWKG9A+cJdoABh0/uk459/jvGweMcTELEohixA1XLYfVoZ2Qxa9tTnhoZYrB
# DATA JAnoU8H5HsKEgWyP50p3TAK+5WRUtE6dzAUmQ7e59GXKkajcCT6Sv1VPL1VPYTUcN7gK83sccZCVPRP+PuJwMiT+LgDlLui8vSQ9
# DATA GnXlxnrTzN/RHhYNQhocIEuW/Yfn3uWW4KjyuVG19hB37OqChaNNFEydz3n+AZkK3i6RQ/ycBIhfoKxAQsJXdM38OT/5AqWJ35Gv
# DATA whcgUfwtPP0NMZ1JjjESOVOQ2/Ylhi4yeInhUA1SKOk3r/8mLU9Gp8ttYkKdemKpZQI5jVmSVgwbJRwSwJbRJ+kjCY9FwsTOdW2h
# DATA oGR5UN8nVI4SK9P6OJqe3eU+jHVA2VO1JiuoLEa1wFWZeRqChg8KUOFf5edfYotOWOPlKWa13uO9994rH4ASsZ/bOwKzV5U1e30V
# DATA AaL3Q6hH04Z1ZNeW4lDR90RhYmqg4XNKO4b2cRIk66YahymENxMfSGrBUjN+KGG9lDi0SqYMU5TpPvf5Lyet677BNdL2mgnhjYA+
# DATA UFoPL62YMBXOK0ZAZg7GaTc92UVJPsokQsJPfzIa0o2YIQr3hilX4y4iElFJmIPACQU8+FwDfl8J8Lgl5Atm6V4UsZPLjDIJ2TPy
# DATA wa9epJZbAW0laTmDbeW5oLyGUzFVeQ7cEJfFpDzraGNyDp6+6D5p3EjVBmqkTqiR671rc+TLbyV7xzlw3GKaKKzD09SZTY9Hkz6c
# DATA uv7zXAIPh/kpTuq2iLNcTYjtXmNMyDodjcKaG0fKPNUflk2BNCmT/lPKv9pyjxdtiKVF14F9vO91i675XiCR9SPjpUnsL68dcMJU
# DATA JQSXCdQseGopGkZUU41Kyo7zRpTOWHcB09NLGKbJ+3buJiY021+Oojb5c6cj3+w77Q/IKR27VYcUbQI0KyTokj9QP3TroFvZR1M5
# DATA SJxkDxjm9wHrlykI1WhI5DEJgJIqUB7B4fCCSU0n5gTVxb3dOlM43FFal2JbapaK4qCvFx5HATovhu70shBcY9JyDMM0scxyUnf9
# DATA jcSYXMOmaq3ib5ZeS40rvko22AdZaDIeDcQbjJ7BBiyTHXwm7oVOYk5b96K84iNZD/elQLhSS9STa5auBVXj/S4ZnyU/ivueHHd3
# DATA FZmkBgfemEQ6Q/JrO4DzWm16e6BVRpQNT7v3V1BxldpNKTGVKxNGJ9OGWfoY/NRKJ6DG2Vcev4ej0aBm54qTv3nRu1PeBU04pOCW
# DATA gjaiCgk1RLybiRqePmuSGwfIM/kY/6gxGtm2PBWarK157gf82sfziUyhqRdjFlzIiotzS9bASSIxFAEaf5pcnYq6Mm4IWn/oi4Ge
# DATA NEO8PzhZKAMYOWfhT4QkLMvYjbOTQRrOr1bRAZV9bExf4GFgIzStmxxl/RZZUHO2wsMhso7AWovg1HqDHF1UQpW90qa5yvs6uqO0
# DATA T3LgleoBWtNJRrV/I1OR3/0hJQm1H7GzGnCKSX7aGQzsW6ZW4hnphT2ZauqNqcl3NqbwPLsrzRnwjCAPqXElVKeR3DqVKvhKa3EN
# DATA 9f8J961foYX89V+JnecXzr1K35n0WHgrI70dtEJVnptbAY3zfMPCOPi/MT4lBsyOqE8G0cjUqVaV+USr4FFjiuRWSS5EuwejWe9o
# DATA 0KE0jenTLp7rbEEfmZ9z9iJSZmKCHJ316rdkC/tZsvdgt2RRgP+jSU9rosWks4DVyGjgFaYtDBLzhYYIppwvpnmHDBMo6Pc6A/jy
# DATA zSDwI3awQBXun+GlG2/l/vqV94iekms3wDnvwruHys1czzOL28t4kbj6BRe42Prw+v+FqKu/qlrdF6FK+qev/9JfNans6exbJxp/
# DATA 1jSd0FvLP/yLbQRGj7ig1s2bN4SnvZh0zqKD2MSHhUv795yhNrmxjPZtM9y8vSBzpoE8vcBAnJcuANjs0hn3aQQUXgy06mZN52RI
# DATA ujF/+/4rmxJe/02y/miz7mwWpp2QPBQ/TT6DngPXBZN5QlwXZAOL486EtadzrLXirBGzvBIhduSZiLEMe2WLIfVktbJqvlK0lM9Q
# DATA /fZK3LZaGwncUBNaWGBjNgKZWUCTfMNYPhkNEBg1bbFyjFJm9cy0JF+VMU0tYPXWHoRRUC55vvLGdGYBwO708YQShe+nsPb91YOL
# DATA zSUYzYYy7tV9XmbYl+wk2+3weEjLzPWaBGC6zLgCJlULtIgbb5ALlv3wiwMHGNWT0jxl/hn8TybfS1wpW2m5bSSv/oGo6l+Rj8lP
# DATA 0Tz4C2rOwXJsFldWRcwX+BV9ys+FK/1UHv5KJ9BhkHjyFDwkfSW+5G1KFRSMENbS0HAFEs15HZ4cC7QLQfT/Umzdn9ugYQ8sypZj
# DATA XBLZCmqRosNO99lsbPkv8AN2oZATt+ykSZxT0Ze/l8LRqjY0emTZRaSNCpRuTSShs58jpWlVWgGiYk1bfEkBdPAE/otOjoz+TSNX
# DATA l5RZP6ciXygq6Z98GWrC9RV+jI8xwWoT/mDJnXLi8UJkWvwjO7cyuFZIvy77iopYdikETkreNvza5+rV3NpzpHCEnizgm6zYNvZC
# DATA uM87I1vChfK6ndNF/yi2histr28v+IuuZvjyQ4Fh6pkFwj6tC7LbNW9LfnQE7Ag1jS1xPXEo6JU4FZRiEyF/pVW+1JN2WJjCzDRa
# DATA 6s52+lCJFSxti6tiART0WljZ0TxtC7QVczOp1avuwvewGWv/PdvMvmS5EJ1FVNOlQZlJzmjpXIUUhGOqsisvsA3h4DLbd6tT3vJq
# DATA 5gmA3K9I46Uae4NgOqtEPWlbh+lokhfHNRV0qmdf9+WZeoVVwN8rHdLNLlVtpkkt92KtwB3vklaHyK+nHXltZRWipMKLz9B8iVZV
# DATA Tu/cHzaKfCr1AGqpVJJgbZ6b+IJs+ph9gj5uxqu/00s+QfwszTyzD7VwzD78jS4KiH4u7BiT6uEcFhqU3yYcWXnemawM+ocmA+wK
# DATA MNV0cVfl/1tfrjTD5NStP2FP1J9xeIiOU9c+p77GAi7pIGn8F/v2xoLFLyi23ZZZvlBOSPDf/2AnjCIYK/3cyxSVMUhkDvtUviGV
# DATA 0nzMkcyZhNPezSdYIBDaCPybpaAhVtjptbHyuRLCrcRqqEwe9H+Q99oaXfYFCao3tNoO6y2GWQshgFXmb0VRXUFIZ80Bvqwe2MuN
# DATA oNN59ZQi6F21RszEYuHmgVWFEf2HLUA5HYcA1Ut3z0sJNgPtcjOC451XhjTJJ+SBztxAwDae2hqDBK46CML/ThV/pMulebnPHVK+
# DATA D9lAdaEidmC3lC7gHuAEmC3oC/5ffB8LioX4S1IFfoUum+oK8KtKp3E50rfZw+K3kvvyJyzRs19gCayd4lovzswpmEe/9zUVPYh2
# DATA sX+dE4s4lgANt8xDp7by6YhA1kmrHt8j2WfPyajEXEJmKyu1qeE0VFRKI/Z+uiszcFHcsZQ8pMWaxPoWqt/PUV3K5eUr8V2UPvpD
# DATA GTYL/KA4bx7Nks/ChWJvtCswKZN/4uAK3v6QBYgPaRy9/PxHzs7JvGzvLZixdVyklpwWzgCk4dtye4QI0NR4neIMSIB2Y1rsvnxJ
# DATA pNfLe48QQek75ANeC7ZeAWK5Qii23p9jEawnltTSP7qwAFeyazu2W5WkhvEcsFSy5f+VVcne/Z2SVlLsZKgV+GoR1v2lZNN109qw
# DATA ru/nFOeHOdB/a/TLkZXHFuy/UUIAfe6Y8rGlWGrNDnq4wb0pA6ElYXovqJ/gfuIF2YWOthexu9LQXh730um9uRGWpHhBafrL3EvU
# DATA wbQFpxo7oTbQwjrnpmJdqCwTP/ok6fjXQKFrbjC1+La59hRLPZC5SaadYQLL5SIooW/Tcs2v1ilcQqXguPzZI7qeiXonnMo4gZuR
# DATA +lZJMOoKR9ulEj6RFshZWDbPHTBJFuypnmibT3vaHUs04AViIP9zLJMoUKYtHNf3CP2pdym4jWRGot6EFL3+ex3XgMYFp7nWXn5B
# DATA rMxWWCotpu+mKtWBSHH6JQlXf+4GSBnNj7Z9ESZXm1vwC9Vid+PBh7t7G+sP2h/v7T3abT/a3tlbRAo80laX5GVVX+dG8ftLyXBu
# DATA qX21xfTXxLt/qkgzkXTqJNlVKwNm4IdJuYnWBPBoA9Lcv2HBS4U2xHDLGP0XVa0ZAuDSXhnFCkuYe7DqrCo1c0gX18rIFHz/Mz2Q
# DATA 7SvP/mi9UMIlX5e4fofNGRYP5D72HSsIEnLHoOD4pr5MP9zZ3tprb2zdb9/ffri+uYVXTNt6ZK380frWxgPTTL0xQi/aN7hQuhWf
# DATA BQ89ILKrKgZZYV3daguRV5IeR/BYtVp0aEwRi4tPG2mWV1qLmm5cmIEM//iD9qPHHzzYvKdAoQai8IAw+MhNlVjlhLs/ZG8tDZd9
# DATA V9VJCp4hKWJJ4D/tPM+XI6nftB/vkk6OFcHVCOJYNrEo3khDVWrOZmstzqdg88KWbTn2bNctbUleiGhWcvFgCZouMVFNqknqkpvB
# DATA M0JVokMBAR/XIsPVLfLjzCy8BTjXhNK7wIWFVzXg6HSY95wBY86M9k3E/aIeR8Ks7uinDzILzebEOF+aQMSO98HSJWjAN3kIX0Zo
# DATA RbOCUpy7Wy1oFhCohyrLUunGx1ujS3zJ2aa9YwOfyZZrxV83l958jPkb9XXwDVcA0OOXTVIcHsXUebBPFlX6lREq8fcxv0xptRRc
# DATA /xWxZOdyNQOKEZBgBCsw/b720LBIsZffkxmUFZsgfZ7r6pyAf722RfG150PZCWWxRX/B/bBdvZXY5lNWgOsLJLfBCZJPX7VQ1JlN
# DATA R6kfGPDmFka731IfRbuYiyzLNNQ2ac9PkTpWa1vEX5G0vqVOWDJwS8340q5vgWvjF27JvF/cLqnDoMPmvMtTatwJFLaSlNqi/1qW
# DATA vpZjOAFGIE63/A/JtmgBbPn2wDCfdT7B6u9AUwXJWzWH3tmHIZuDtpo8VA6za+FV0UrrEuZYSmUNIcmMv4Jzqkpdw+xuHnHhRzHE
# DATA hTMELLynumwFg5BnM6ltWjJRz1OMhq5egx24TtStDChEDX3AxEh15nWo5sgOCNeuyace2SJI2E5rdmBCLcXKi91jNKyO8xM8U+NJ
# DATA /zkQOPqZlXrQR6x48Jfjkr2wb5vvfMcON+2ytCmx/CT8SZiyQ3ckAZ/6d1Xcp27JNvyO0eSViAPSjlSKlO5heiZjl/LrjIOxyKfZ
# DATA U1JyuG9bL8m9mEoOyYpPLikjzOvocuJCGfRi98wyQcDexgMTui+zrA52MF/619EF1nqltcD8IxHpPKrxIeUHrnpZRvXyrEQC1Z+R
# DATA dsLzdrGGUD+ypXiNgLjMzR27Urea0+XE7rkKTGVQjwnn8zejUnT/VvKAckdw0tRZIYXtOWdQWiTj2SGsKHm88yDhzHxcr0dSQHAm
# DATA JIDwJC+KxmI6Hw7twUKSk3zAdWCGQgIEedkjsDS+VT6bk5iqtMpGmSlDuvXyaA97Y+AtNn20MUL1RZZUZaLYeLi1/un6dzfarH0C
# DATA 0LH/ckyrQ9uiBsmc3DtAGRZcURmqy4ooXZH++8LObPJltT9b2OjAswAtdKQi3eClNAbSpptTScHQp6h+PWHkG4xmF8wrFksqplme
# DATA 7rQkv1iUwOqPQvoTp+Xmg4OQX3u9ESNBdz+d4EFiAc3EvoXVOygG1sTsFpTG5DjvT0xktQjFnKrjxVRS4gDnPhM6YIK3dT9o2WM3
# DATA Y7S46cfLOteuE55IdaA5OjGLwVkt9XQCNMGE7npOe3ZxNo679eKT7WB7O055bmgul32Q+CtnLnqRKV1FJN8d/u1ECsaa6cxgXERC
# DATA snLnheCHAr+TlHKBXRXeaa+V3NPVbnK0g1bKcUVWOHObUxJi7e8yP3lCPNLXN2QrG6UOU2eRP24NJUlW6W8sHV3mZtgRyzEJ3gQQ
# DATA yTMcFuWKz1EvQDSSvkWc7QUMaryFy9uDWDWrIkaWBeGC2HD0Ox/rqO1uvgyHdJLbAd69fFzoH4ez/qAncfFwvSC1CnpAVCQ9ulbb
# DATA T5d7kopSwMRev9wluduRDvQal91yM/Z6AAq4bRm0otIbM/FO76wqIFsV9BZvbuVQXyPVejPMgWpS1jdgGrV9zB2fv8i7s2nncEBx
# DATA 9ZtpNH08uhhy/gDCLD1SYwyYl1EhabUPpPdfHrM2nAgUTgapBJYbogCGOqXHH82mrRurq6JA5nIY1gR39Z8bbt2Lizgl2W4p7JRk
# DATA R78mr37FxsxlFZn2+sdRrzcTO/ulSjvEuanFn+6fSM2Cnne/hoNIufHpMid0CaQ9JFt2MmiJ3ihP7sg0iWMrDviWjEdikDOcsc+8
# DATA t4zd8n1ZQi+yaH5d6U9VqTdhA+sofLifRbApEm1g8rYuzCQXtGDYjM+KQ5eAEvLPf3M2eDnWNjlhFAc2YxOi1LWJ2FRh0KOyWLQO
# DATA n1N8wCvigDwnBbF8t6LTe1BppaLBIFdleCOp/G2uqrihdCGdZo72xcqE46Z8CS4M2lvdGM25g0ieLFmGJDIy+X2LSHYU7rcxG5KX
# DATA 3km/wGtTe/TM6y50o3KFB+6mbmXDkgRY3iRMYqy6mt8Jp23mmlORzNbWwbHdBTOT69pMda4E4oZvmfPdck90RDxinwEWh4TsAxa2
# DATA SUm7OGEJRqUVIzuaM6QV8+KcNOWhWcLeZDz2Ksu0sm0eHYgKAY48RZHkdArdIewU5bIAS+Up2R6e5Wd24ucL0mKTTdiKd9NwXCRl
# DATA g8RQKrW8Cp34JbkYIdf5945q/us/reYiH6STkwNqp61zs8tJg2pVphrgSssnC4t6tgclSJzU5hS6+pN5yc0biV2HXXl3ia8YFp/Q
# DATA vqqOWeTSB8aRvS5CW9xk2zQFsbaRPpBtSB4h9QuuiYGhgQrb9rjTVywysL4QmzMP65wijRs7KZ/mWRA8fQ9LdKauT0kJs/JtNzXL
# DATA RKbiCkp+GIpEKw6Tfd8iAXK6d/1vsG9MLYtUNBV7/1Q0zC8VyJveDtQTGwYSUEQc3nqcNazoDfgCYGq3xMzAdovz4Cax+GFXVV75
# DATA 7q6z2kWg7CCrNYi+90eZopoVyVR1LeWZeiQOQ8hKrj0qO+MVdaGOE4BQbIqKfyIWKeGPphbJO8c9BeHU2RzQGPmLDXu23FV3DfwX
# DATA 7erN+tDSqNtPoLVxfcUdcfNAUpja4mD50D5Fi7Xk7j05M1hxxSL4FcrB/P+Br1LK4vYkH+RAeD1mFVuc0rooI6Qjw7sJuZouo49O
# DATA N/OTeJ1HkyqK9lMf0ZDMNMtSIYqOM5ZNpDSRJXsQWx86aUXcz7T5vTw3Ivfkr1QrvDzA+u2i3XINOFKg2/MssViWwUb3Qp4T8uMS
# DATA oHI/fTNgqb7eGrjmn7MqcbssieKC2siIfKEjP1rKg7kZvS1LAkaMNKMbsLoTO+o3KkJFRgTS/1J39h92oV4sc6z0wyv5tLtCrVZM
# DATA xAi16fQ646mkvPRiSeL3wwW1DaXl2RxlqK7RJlU26EfNYk92ML+WnUS6yt4WHFm94CobsNk0dVJ5R26gwX6HmqA0m5diQumKgoC3
# DATA xdnGorqlgKEZqUhLez7JjcpFMZHH8qpfUHMV9NQedM5GM4rZcjh5yGsWPJABvyll7dELCW7L0mJbIWL5B/D9Bv0JpNi6sjqqSvcm
# DATA q6sqaVq+UFmlN8yyp8v5leW0MUevGc1T621ILEWnl/lGZ8YJkmdlC7kUvZ28VKQX9GYGd5OH6lKyiGMm+xrWJZnPw87YvoPMSwOa
# DATA 6eKGXOuaFPtMTpqL6IPkuqi37cDziYzpixw9ajNE6Q4ImkSNzWTsC19Wofw2LO6KZnEqkj86Fac0idenqlsVXyNvqVVNyAmqcbkD
# DATA PKilK51xfwXzfa9wNtqUbeE4BuPFisqbNcYsJ+zXbtUPbpCxq81va9474nsfA8QH8O6lym3dyzs9ScpOoD0ZASBGw363hgrzteuc
# DATA oej0GJORBw3u6M+b5RXfud4lTYkL+pGXlrL8vEulL4FdAeRiBdat6Ex/Z1zhTfs3lAjb1q4FzgYA4PhHh6PemZuAWs2UNGE1rEcr
# DATA ZWkRWuUpz71yAdivlRMj8pZxT42Gh7eq9b5pKVjbLx6M4Piso4MRGnbqFBdckSKddS9GTUPaNlSSkWXrp7qQFDsPq3K4P8YSu7/l
# DATA 5C4Ywv07ipn8BWriIoK9twfCg+y62A20w1WpiThJPicEAdF3koeF18i1ChgjtEqwjFZaJI8fb95v+HKhVB8mfyugQzx+V0J/bq7e
# DATA zKrIwuLIF190bXuXllm3QF53QQHLsAthG5twYUJZ6EgWgzwf164Lo4yrTjlYU+JZf+uF5HPkvlKWym7+6NU/wd9//+orMYViqlXO
# DATA 0hOrBB0Gzf5aF2NR9SfYbPkG5s8rlpwzX7/+v5uMA794/dcY+uuXi8HVpREdbcjpyuUubY39xgSvfjHGtBi1zuRpYYrc4S+kr1Ly
# DATA vKV01KmneqbPGmyPoj8dnS89Qa2kCQmKdKxmmUYmrruv7kKDzbH2MIIs2AUafpaZmVtma2MNs7phyFF2SV3uZ1IQB4VW9HdjffJ0
# DATA hujziN7ULPm21W73Rt12O7O+bKBnYEc+qaV6Zik6OIzQ76O1ryxD2jCkKjXY1ntlurdWQzWmj0Y6IVxsQLgpYr7HOiUbbz3iMpvA
# DATA 6UGM69nmxfi3RlJxpuuUxazHhNrqKYEEtqylTtPvorEz1Z3j5XD5hGdm+i5LKr1AX+Sbkt0uayMZmaVZVW9wV1cX2RQL2hLOpHwB
# DATA n8JWePY7Fer1NF/uk3huUvIitqaeYUGsBk7tweg0UKg0QQ+I/eSRS23pH2xd1DKHYgxHbv7NmnfQkOQqNEZ+yCSjMkW9DJkzGXbA
# DATA 4yadp9RUkaTzMl5i4WnCg1QQOzVJOydoH/1hpY4AfcJ3THcN8ps3QX7I1VN+mSgxeaCzjdi/OcSZftvJvMOiAlQE24N9Vk7qOAxN
# DATA kQ+bZNikxCIfdlUGVmkddYfTgcPCHJuwR29LK3GTxohcwLgoXS0Fjg1TyaQo972djfU9VYJ75/6nO3457joXAzPD8N2gaBz1aAC7
# DATA LnR6mtLVAEdwBSBaTeMIX9TwP3V58mD73iftjc9csdPllpFwUMYSkvB7s5NxYRP+uUijVBT1JB8W6IndKbr9fkv8KdEcNZy2rmfI
# DATA gGBj2+Q6124TvrbbiG/tdmr8UIv+0+HshDYc/+wMGrubH+1t7DysJ+b3x48f2V5a/Jz/qXEHugrltTZc88m1rz+tqcuJI+gwR7Tl
# DATA kpotjmoZ9ZP8jEXRiFTO4tfuGVDhk40X/allr/VSAebcmc5Dc08c2AnPZSRPjMtU2NyrfzCiqr6MaLk1cJmIuu/NcdmjxFR2IhRJ
# DATA C4NhlL979SVlmfyjP/zvgv876Ux+cAh0Y3z29Y2xCv+7dfMm/Qv/8/69cePme7fUM3n+3nu3bv1RsvpNAGCG7sIw5P+k+/+tKyuz
# DATA YrJy2B+u5MPnyfgM+OjwxtLVq1d38k4PzjuhB9zRMS0QpfkgZ266uRfJ9Hgymj09jgVQQfsG9LIkPE7J8eo32pWQyiDF6k3VU7i6
# DATA 0/1ZfsI17hgu3OoncgH196hYImcTvIhBE8VKUdJWTSZ6MKCy6k8cU/1tX+e9Z85cXU2dfjrr93gOQjDVHOhiCVQebsvAWLoDWFCi
# DATA 7al8+9VXS33dgUXLPVyXARdDCEgNJ2MsrNTvwQu75hG7npAAICFGxll9yXbvrK5nTnG1wIeKaa8/bPSLznR6Vgsd5NwVpA/ZCTSx
# DATA gpug20kfXdRZlh4Nqbxbh/OVn6jvm4krCcuUZOsb8m+Nl008ilfOnKY/HM+m6qUG79ZoJ2cVua9WRcWKeifaVVkax6Lwm7Y0r+F9
# DATA hW5qILWM0dyBQuRJ8RTAD8cBUL6OxR1hjLnwwYF1//AHmq7z3m08OHRcjjjUiPRbGN5lFrM+7psZttv9YX/absvMWDk7egaIkDpZ
# DATA W4yyma/LOtYO5+o4d0t9d+Ug+ZK13jqJwrlWq5ngPLS9uSXv3YL3XBWe/1RV4aMegx6MHsOzjoEByZuj2dQ6AwBv3bfqOY2vp9VS
# DATA KS7IbGFmrxe6dv29xir8vzVcLFUQxzb4o9lcS88XmfFOfjKaCq0r1I2eoxN4azsJlybf3f04mc6GuDI8DNgitcOLBkcN2kv6izaU
# DATA d1BXdV9BuZ1euF8JHpLr22fLH44mp51JL+8tP5qM0NswMdtpv4W/8J2BwDnDzhR1WQBAUi7g3J3QQsYO64CiuG3On33sdIoKUpeg
# DATA 4lw8gbH8o5LaxfnciRKjglEWXNBBc0zhnlbY5or4MV27ZsPx3Mk0rDfDxQVpu5+uc7HXH0iUPCoYP8jh+johmmY+92tK+462ZLgo
# DATA rUUqH9X8Ay2+vvgx0UUEC++JdT+it1lD2mbxddzjIuTLe5JO2QXUi+XT01OqubmsR+V85mbEELKOqR54SA4UGtFqghGTtRtW9hY8
# DATA qR9t7Ik1dS1bwEUWECXEsB0LexA+aLUj1EEAtvA/mmy3NPl20qGENhC68lp4zVdrYgjKJnZznlHMrXbvmqRuXFcGKcsuVWaWwtzP
# DATA 0lGW3E38b+dZi3zihSKcmg3WIIaL6ORpXuLhJWzZKe7KM4n5D1/ISKQdyFiCiFp3qqyEYR5WNzuQxi+vZ6RxN6+/X0/eXb2O/7mB
# DATA /7l5Ts0Uwt5JrseHtk05QEPUB1np7gdR6/M2hpA5Oer0B3mvSRwjUZ6zZhGZHbgW2Yha1EZVT/YYeWMWqwrg/d6hAp8Mc9LYCmBu
# DATA o9kQHSZOoGk3ebS9u4dYQa6GfkQfTg5udydjji8yxpiwVnuNIumPANGnTkHHvJgN8BD3pg11Y6G8fF7XdWyAz34Aozdm025MlVXa
# DATA Wb8YcYFj7qwhcf619HvIet9ZXW2urnrRBtxXY/oDtETEY7b0cNJW9crftKITlvMlX3QK1aLmt26YOWdmvjJVmPT3LLvi8Hk+ATm0
# DATA QOfh4k9nnR7KdKNph4u/YqqQTn/IdgftU4w3P4fFS21X7IUt6EoctVJNyF1mAlCdDQaUnL42SffXl7/XWf7B6vL77eWDlzfqN26d
# DATA wzdeRG+pfMoib2+UM7M+6k9Jeu+ZPP8Jw8FDzEkOH1KkkVXzuX3SGZOAwnciFFDW7+1tfneDzAxw84K7EzoNpfc3d9c/eLBxn+Sw
# DATA /gncJ+nxg82Hm3v8NH8xRlsSPt347NHmDj8dDdvHXD3MdKHreRnYifuKLp5hZjcXIsNnw9HpUOkFEtXTEqflOMHsjDBOjwqn86aL
# DATA axZw4zY14Bxsq1nda4GftaeTztFRv6va2Nu6mtxp8RD4x/urq++tvf/+9Xdvvndz9f3319SthVrRDCKN5q1uc0gur4nMAnB3hjfY
# DATA Qm8iOhc/PSPZLLKyNmLvtK2a8SLS4Yifp1ljNh6DLGzyg6n+9A1la7u9s7EL1Bf28v765/jPpxsbn+C/D7e39j7GPz7fWN+xLytl
# DATA G1XAaKMJOmjT8ImZFvsMdSZ46Ch7wEEwI+QCNJBtutWrN/O8rftR2fzps+Qw744wNYFuaB8DSc3OGLePkNxXKHlwYGOreUwT0tht
# DATA DBT+4Ntb7Y+3H9zH/s+KRJ2B22T1e87HFflaT7Ta+gaHadHzU0NHDIFii7qmUVyTFXfbzivyvXwyAgbaGRYJxsjSgZXEIjapaCQb
# DATA L447s4K85rtdLrtyAr8THiCRA95wLriIzHdb/qD6wAE013zfGYEz4ZShMIp8nMejqmhjdKMKp20edpnPmXN/UihyxcYRz9/M37Id
# DATA BVsGOnZq8Oa2SaOTHM2mM9qqIdrkioScbo1eyb5ex1DVWPBw2hU49LhALyUu2gQCTfID2NzbIC9P4VrPUzzpnCUw6pB5QWdAGSCS
# DATA YowCv6IdnafkirrksOKXhm01xVNaobgqca9p+zpeYI2cweeBX6Vcd8bQIHmsrDHXgdgtr11fvrG2d/1G89334f++FyTUSGWmD3A3
# DATA P8CYURhPSLjzblcRjqYGLHpMEAvbRPo47Ax2ka9TYiQUV6lqJjp11YjfZ1mQ8iu1zHjof61XAqRQsnSmMc7F2udeuzNNAzFtX71d
# DATA 54TSPuysb61afn1KoGJGkGepXS1oZhHTFrrH16RVlizDnj4fYDgoQW30ffYQKI47vdEphosW1jJMNxch32PU7HRHg6Z1FkTkIq2r
# DATA pCdi7bPlzKC+A6mLigvVVcAxBmHWzKzZy4F+PoaNQ71TzVqK0vSZBT5ST6ilvVSveVGYpm6KCTU3xfoEnn4wi3dfUApvab2vemGf
# DATA P15l5lcOiYRZVmu09dyMGtJVOVq1+QzU3BHUTN3TwNeQzM1mjnP8Nsk2cNvnFvjrxvVF5vxIzVXrYx1R1RZTJZoH/iRRdZJLKUaX
# DATA dMpR4iXiKQpMBcFWxWe2NUpCFLY1u3b9IEvqd9LglGu1jSxrOUG14b0iHlmDcnda6lSVExD+3F9eO/DxpPLasHarfusm3htguGyR
# DATA jbGDrlmNq/R9naQ4RjMRYgTrjAf50073LOIpKwAMtyelLgjvKFJ0dhhe3+qas2n/OqrWJTcxtM0Me3lPVvOt5J7emgSEIkCWKako
# DATA lddakj+HNZwe59z/CWluiAN3MCMWukShBCMXcro/MiXq54MeSZnOlc0cnJCsuJSDqKlareGX9RgDK+NcB5ooSj5unpVDkuSNggtb
# DATA ERSaoc8lSjXqLSUH9+/bBHy6tOpM11H2vU5VZK7YHEr3azcJzHambwBO/+mQ2NHLAiDLmOCqNgqnFmnBPiyUv0wfnigTp1Sl5zZC
# DATA IcczM4x+dEBES03LBCEp8tPGQWudcd+5eisyCc+VVrdG2ieMMsRoCzIzrxyeLSvcodgMhyagSKaDxjpHORrGjJnAzvpiTJ+2Q762
# DATA ktoKeSs/Bi8FtgVwsM08htdhFdc9xKOl4m0K0jOTvIj2HbLsYAlutmUgLA2PHh0dFbmlJl+tJ2vsBeF2qrKNzYXVd7jHltIc8k/K
# DATA rvTHJNzpN9y9y9hIxo1nAKJXnEJ0P6VfbpVG5wUhN30RBkRgQ6PCoRQ9WPNiMapK4BfnA5WTFS5zZIimHbrN2kD1sJNQKsME7t39
# DATA US/14gnRxVhyse7LbA7C+NRQ5ZRxAjnfTFQ+7/szNpbkIorx0BTSWFBSN5yDrhvpBWPmQ/QlrcXmkd1mWKi7C/7I/Eqq1ILiqWlL
# DATA 3DkfglD8zGeFDkBwmlY3d2O9lKlTlAukWjbvkeH8Vr9XgunFO92gLuQOikrvHI1TotMgl34n37j4Ny3zyCqXwUtZXFOdVkHcJs/h
# DATA 3KEY1EQliZsNPcd+CtJjn9DZdDybltWzLLMnszeMnjJpA3APDtGWDP0cjtCbBntLSwqVO4MDXRsNnivDn24ryTU4Z3Ih6f3I4Vtl
# DATA 8aonfuaN/pH1vb0ocjQentWst8ALsP9sEZUqrAtu8AnaCc7wIuMAQEXQFY3uMUyoZhFZa2qCTi30leD185O29nawJV+rmcOR0P5u
# DATA udtw1t17j3f32uuPNtt7259sbCFx3VGFW8kHis3DiS7IqFTELaerh+s73/tgfav9eHdjZ2v9IalflM600wPhCXrQLj1WMUotxse7
# DATA e7S+u/vp9s59uzv1Cc7JAo52KpCfmmWghKZ5Bs1lhZrqYyHqCfWnfadr6tHOxSpP/BVlAoxjb3NHzBfo6l9QELFRgEUZV19EiWX+
# DATA BPN6GPa8n/Y9ScO+jCAaGvmn1VIO3vxFmzo0gg/3n81XA/Pn3N7cqOi8YD89u8qvYfqwVldMUPduC4lpfsR620X/B1aWuTpbKgsR
# DATA FvaNyKrYFI1REck57pyhobZuq3Zd60sEOPLQ6DuV67S6k8HdAq9lvtWXQ0Xc3WUZz3pQV3OyZP+DIJu07syWv1QOOnVpUY10l9nC
# DATA vNeiBARKzoHGlv5e/+gop5xnfCO4TYOOAGbIS0Di9bgx+djr4vUyFToWAvtUAR8eqj/t2JpmdLlW0m5lx3WX4cYhKn/veoIOHKWu
# DATA 39QdIZWZsnfAfYECQxjyDtWTSuY5irszVLpHZUMREs1gTc9LGbSdRtqwZT4RKc8egUZ/wBNCVKrR2vQx91wp9dCudCSCQjN5aYSM
# DATA c5QOO70zeAg3WAowne1fVRtylas9zVSKCWyudLtcq6ML4gl/OuczVNQB254WMjxPPztP7SmS8oa8AoVscG0Q6KKpDf+mkI/mydzX
# DATA PBr2aJLDDJ4eT7Xd3OaIcF9n4bmR7JDlIzHb4Ebx9CZnbRB6/ICM9D7sHjzXUYFsmGcyGB4dN85fR9icAWHFNbNTZ3rPdi0mY/70
# DATA GA4JTu07hOkJfIBsjuwLZ6iw9qd1DxF0UL5eDCizJiPSByrmRTuMKuwDUorKhqsHDEb6ZWrjUJoM2Xf7okbEAG2gXGRJyMTBbWXG
# DATA jpDFcrpu0j5W01rjUhtJ6Ri91JW6W3kSVInwwIfVUOSgG6FlLm7GR/tWsm58k9C+AvLvYATsVnRMiU7Mwh7o5EiMSUuG3T7mxKak
# DATA 4ckhCKi9wRnfARvRgZz47DcHcRzM6tqruJe8rmJe5Uf5nqyXtdkY+9xH/J7keP7G+pxPRwYe0eB+RHVtBTHl18M1cZHNxaeuujZn
# DATA prLzmMvcfNatbvvAhoCt6GUT2VH82sk1FcO9EiapFiBn/CDKLkUWjrBHi3tHGJwoQ4XF8VCl3HD34/Xr797affxwl/xauM6XhEE0
# DATA iuMOvKyNvTSvx/mLXv8pHk9S8yTEPMZcJBJ+PxmmbA4iCZj08dbN7elgdFhLrwnpzzKXhzJF7gkXEzBdFRS6eoCszuaMdiP9nJsp
# DATA tzanDT/EBobr+Hsxl9F1JqSzZvPX7cQCN+mVChp6Bo/R+i6il/ApkPz4mI56dKjSaCj6paLQw5hmkofQoTb1Q8FvR5pbZCf6Tcko
# DATA 7lVqoZFYc7DoAHR1WcariwpuJ885AFoHwN5agxt6bBCS0sLwcNv3S+kOTWfW67LpgHiyzMnZYnHdsZmckZmgNAo8/EDdhJblJlT1
# DATA tYrqjgZ0I6atkZbcvQPio3dXVy35QQVnG2A3k7X/9qP/7V30A+T7prYpRu50um6LRNXOjW6dF3R6wbuIFZlK7sP/Znd76z7loi69
# DATA qjDBudyNQz/VRIZqWLBUSfIl6m3YS69hmbksAkDDgzSMaU6hi5aEQ8GwWXkg7dq/hHhTv07INx//+d7qzfduuvGfa2trN9/9Q/zn
# DATA 7zf+c/t0mIyGIExPKaNTL0+ezjqTXkL2itvJszwfU5QTHjDgIZRSgfxSzowP1HM4kNg8GglKNzypsWWFcMoTTsug4zLhKA5H6kd/
# DATA LBX43jwy9HiQvzA/ZtP+QP+adnSspyl4o+NI85MxkoqlpT10MUxUzUPUE3PuO4JWurSzvb2nNPWcOVW3W6Y0ejo3SbZ0f+PD9ccP
# DATA 9trbn25t7LTly3RlNJ6aj9Klx1ubXo8FEaWe/Fs2QEOlwcqW7m1v7e1sP2g/2tnGTIJub7Oj0xW73F2j5/eIWzQZ4Yx3N/c2LttL
# DATA wQL7vQebG1t7l57KoM8hgQ/XP2tjB+0PPt/b2EWnSBMoo1/icxChCYTtvY3PCL5puv942J8eLN23pDmj9CfUF20W7enSOl5JW8N8
# DATA ejqaPEP5oCEeQT0sDzBRcF76gByzWicgy/TJgC3tlval2ODBEvLMFlwYsU7e0saLvLuLboctfSblPCZViLNCswLardLKLrFLJU0T
# DATA OVULZJ6l/U1Oinuw9GkHed0HZ5GJASzUlm58uPkZQmffQGILIUGxjgdPsHLtACt1qEfATA9xR58MbaGY80X0GIi6BZ6gopWqrV9/
# DATA 9AhH8ga6RztbpAZBZEpH6f5L8+W5OxfGh2Tv3qP4RCQeV5qx2cJMyBj5rqHo5FbDoqgyJ2UqO0e41br4O5I9JAQNqZl00e2M0Ye1
# DATA zTI3P6wohsqj03/tYlzqliIY6ES3aFdTTSMb/XHbaUn1vvrdqW13MiEleLPuvxjklLZnNaH86fSiX7QJYbqdYuo+nlFBUbpB+bc1
# DATA O2HheiLNuhLyu/kI+wH4DfOp7WqUOuZXFAp5rExXEIStRWMmdKID6DnTp1oov2M9XeekPyBX4P74FkUxps2Uzf4mc2d/nNpjHsFB
# DATA YLt8H+f2kmj8efLy5VJCBbBFtsTfdAlCqRHVVMejkZI7QaQcTdCHanltFe4haMU9I3wbT2/DV/3uyZg/zeE6tKyiv74/g8djuPFI
# DATA k+e3qhudn6sZ4W+eUL9/RHf/q4PRVRkRnr5kOJwnBeJF8pJWf27e9yajsd3fEccOl6xRva1eJfQG/4dERW0cFzAl0NYms0GujHGW
# DATA QQkPUTo8mnLsC4cf0weceC3HB7Qf6nS6aKx6avBWUuAfZeQv67ZI3Y6sD31s3uFED0ov1xmy9yqV002gb+5OJfLpDAu+KGK8yFHa
# DATA y8kTIkSrJ5xvODZxOoJSmB6VOwQyfbtTy1nu0n+P6L+pECpr/Cz8oqKtlGbqwmXxtD/sjU5rGAIrf2tvwXWiRz29apgleyN3ByN0
# DATA 4CdvQVjVvXwCoiERDJQjMZ48EXKZdCdwnc6ljDLD5Y23n5pGt5CrRb4BDlwODyyqAmDbGiWjU/TbY1m6j2ZpYsuo0QU+wXZnxdkL
# DATA IH59zPyG6cUahlCDhNGZkJfqnzwprpnzDz+evES9DAEBLrDAL1Cv03gIUuXmg82tjdLCgzHQFARsD+gpYYbkDJwLM1F7WBgUc5q0
# DATA Imkej+EyT0c24ZIfAiiysaAtXeWIYFpCdtRpwQcjUWWGGnayzzKkr7lZy7D6QMK+eBbF14sFOshUEF+3RcK7nRwNOk8LxZpvA8F7
# DATA YgXCc7+wwTneOWY+N2E+Me2Okx5dKf61GYwpqN1XFh5iJigUDMhnb85mpYga6bcpPvM8jR+f6EbZgwKULjeiwAj/XHv3hOegiI2d
# DATA ilVEFHFGwnR02tWKHLqrvKtsaWMnP+Li7uRFZflPHfXqdHsbTTrkQ6Vuco2TZ3h7GqNyvEVDsbcURaWCSNRKG4SLy7GUtF6mvKOe
# DATA yZCHfXsZ8nA0XjOLbvqtdnvSE2RIOC10IK9pY9LRUlqZwZlzAkcF+8JL8Tf9nWfKgWZS4NG0UEUMMYOiVEOj/CKSO1FqSLcuce8z
# DATA 24rHyuo1U44Rfa4zr6M6TRP8devdd2+8W4UAyhGBbyeW3yHMEN2i6LLfOD3uAyFN4ZkbRAwPSmu08qIDlzj1nNEmeC2xE14T8pqL
# DATA fI10rJbBP+0ZrOEKJXmCG1oOv+a0p6DFP05WR6vXr1fB5/EQvaWTxx9+mlj7pfq1ozN4oLDQ+0k+7UiuEtWIp+GTf3za2G1v7u5s
# DATA fFRTX6m50mrshyUL9r8L1/gG6+Qj/nXfd8nhlqO1DMjImId3RC7U6IObnUIc8CIEtOFg7bpXy7Gsj5qKE3NN1G7YC3xTwCU1rzFA
# DATA SOZM91eX3z94uVZ/93wFuNUTtLZwX1klBUaIy0wo3/tseCLQYVtuESOkmO5Ln3MvcpS5BPeoqLL4ydjk450klXlmfm2YGhxrzvac
# DATA Up1yVd0otuflX2PS/gW+IjO6AXo814/p1ipTbDj7omNJNCPtuhDxRfKZOxMMJ1d5+r+GFZSuIu444CGE4ORb2nM7p7voO3U9ULw6
# DATA 14mlFJfkgVqDiuL5yeh57iS7uCyHksyyTUMMKvQiNH3yDyaXAIpqxUdZaLBEmz2/w1/Xlf83Me5xjF/TV2PNpo3/AfeyCNsmCipg
# DATA 4s9ClvQvhwPrhTpcSfMKvZ9wJ2qrPa2i+P+9MWn/HbGvu8i9LsC+40Cax1QtwzawOMqH4wR6PvE5/j0e5omnWJanDrt/RFshxoEa
# DATA 8snO8tH68oeN5srBO5li/DXDQGvfadbNr+w7mc9R/V2hWc6FUQicSo7rY5KiDjTY/tqBl2oI6ROLEOajKy2hLXjnZgpy0hlzGiXu
# DATA 5vqBCrito2MRfeGd/sVXc5gPRujRPh3BREbTY/KIJ8WJ7YUPNDdmSBBaa7IOwlVc++ZHyK/DOK7V9iOM7cCCDIlf+1TsXDM7tECm
# DATA JvA+nY6IFw7PUs2K4L+ZlQiRLDf2wZ3LfGkZwotkFW4J1jnc3eO0EjGp4oG+Nsar1+2sQ2NWXCbk9QXSyTzpKuy+BFRzpQ83vJqs
# DATA bPYNW58LsoYHp6S5dOEZeTBGoxdA7vyiREn0/PoOgtJxXfwK8cCC8CySTBaXnBfcSIOMC9XRUejuiVsRKIsENsg7w9m4PaZinpzk
# DATA UfkwOmcX3+ma1HapIo5rZAWSKelNuQIaDbEHsc5nWlQw7SPFkGRG9FUTwTw9PreSb+jyyZRt49oE3ZOLnMsnicRQZKy4OaiI6aH0
# DATA bi3TW2PgMW+BM5ZI3BpNP0QnjIiXdZBJQ3IEEb9/sPVJDcfRvH4OgQ5AIEIWQEHP89zOmEEylo5ZNJCh04F6s4nZTHuGelYibKA1
# DATA MjixztS1uKHCh2rhaBRwYE+JIxCcTjRsvrv3WZbFh/W7cGSo+5s7LkzjnXBotNdRLZDGnJ4SKvLOD4hK4crW7KciXLkeEVl24X0l
# DATA zmtvTmyH5bgiaL2zSvlO+axy5Lk3IefABgc8wgfiVU9oAKlpsr314HO/qon5vfUB1iBx6FPFufFzjVYVQ5kcxnS9cnjxGzq1xFnw
# DATA P8NRLauWv0t33DoKSRTzF8WOSDqxxTDCI3ZWwmItedc4OttJbSvR3tg0W3j4ezYm6oy13gxko+hq0SM3U7gtT4+Wv21yUApydY/7
# DATA g95EkEbwr5KzGJZsc5BQHJMpSNCmGsak1lO4U9DxmfD45AYL/NtJpoO8g+pJI98I3tp5gWWQDHPDaf+mssgKB6p7AEi4GJw521pE
# DATA 9lUvRnFUmlnDLX4XAJG+sKHIX8lV+2iEMrK6mBfCvCNjTnIdaUm/nc1WLXzxAAQZP9kraSkkr1KJZYHTf1zEqKC5vzErOKUV3GmR
# DATA UbIWQzj08YsjnJwph5iSR+AKp8DJVUTJ2q0b375pIvbxs0Dc92kZTm7c6U8KKi9cxDLeWmneJW9OXaVJGVJcW4iWkkGHu1gAE620
# DATA GGzl5arhFDLqa1857xFm3XFyUgVZj3SaydwtDMuuWKNDLMPQpqW30ZGlRX86R9zOoMPFsCmLziJYYa3C92GCR4IUZP9n0b+Gf0/a
# DATA WMHK4CvZy/XzqmFZ0B/AMgATxXmqSJaX6WsuQCjZFE45Qz9qyh30o0NtTaJhJOMAK01qicwBsofkS5Z46RgbrErYNOIOzY+USPgz
# DATA QNbU8chSKgrqRdVCPMh0oqFpp3vcltSQ1opIPYt7fhn47nB30nslhEPckXHJ2S6LG1vSfU4wdrBvEo2t1m9dP0/9aVejnSxbfeNt
# DATA +lvYcFaudCl0lbtdYUN/Cn/IqIwTJBJhwBQ2puA3mFqjOE5DaU7r7BwSxz04VE1EtcfDvg4hCeJ+1VbJBFTMTq9p68A4f31pWHKZ
# DATA rsRqhbW0UWfOTVm/Rc9q6A4PrKqwg6fUJFgntfgE1YRqyOepezomNygTD/7cb16nFEv7qee+f9gpjp8MxXcnWc5nT4aUwMehpYiI
# DATA 3A2q6CjNKconmEU07yapRlbdBtfFLVAzkEVKOPJaooDFuF281bR0f/vvNlX6PQchKHkIWSTQKV+Uh/K56RpeMS3jRvhf1QgVGUX/
# DATA hfjajmfD7nTGkbzd486kaKW3//iHd+7WstTrDU0s07wYo2sijQrdYx9eKxwlp3zQ5DXu3FTRZapGzSSTES1F7CT+qZdpHLyTSoWX
# DATA 6OWw5H/0gbNt35KUh/+KtBic9gV//zvn96L944RHE5S5Oli6CRd0BytPkFJDPdMdZ/Rc8hvKs8K/aZaiiYcqctANibsgpomrIfM5
# DATA Tafg2jAoVuQlnRT525BunjadqhacKnlfF/LlxKCa4bTLwH7qu+uTn9lmSrS/pkjh7Oi0rTz1KdGGrhGsp8tP0TXLn4E/U7LIsYme
# DATA KAH/fTF4ofzD9XIoyHEZf0tcs5oz/ruM110k4Tw7OGLT0qbk/EltVf5Alds5BlZe1LCXIxStFfGV6bhPDnP49g69FeRquhnrCB7U
# DATA 7AAxkBfFKh389B20Rdqf0zv7M2xC+06f7js9+tnguH0ruV6hHNdrVrcXp8cs3uGa2uAKZoj7zIyn2i/ZYzVemjwWZpyEaWqYODfR
# DATA nITZAzpcEOklFbJebCah5k6aLmHO2+TxOnGnxfOA5xSspSsQn04QahPaJcUXaWOCyzydGCWi2xJfZ9xnT5Dm1yf8ToEOPgMx3nQe
# DATA E271qXVaR60VQatQLvYTgcKGfTRjJ3wtTOjBMQEmMRwr77nuOIwzi6caxZzxnJv2aXQgzOEqgr4Wjv1oNZVMRjZF3wjoGPpwid5a
# DATA Lz2VzhAT68ANs8+p2+iyriaUiu3kEbkWqCoYduVh5R/BNw6neZA82Bb82S2Eclqq3IniPHHX+E44Gotxxp7+npuE+tpyzcDdMx3O
# DATA s6Ra9SwQzomzBkc1Z2+Pk4OrxkNxNSDVSCXt1rMklXWkIWoqA73zHBRWO2XyrrHhPrqIsjXEyuHQsCwbCkliVJKtwMxcINzYRwjH
# DATA vW0mNOIENOlStM9arNO08vgT9ygRzFx013OU3Ahylq1DRNPkE39BuvN7g1spCthbrMuEEZ/gi3fRBZlEKVqWwlnGQedSJoptvo22
# DATA WiEb6DAxHHno5akX2RpbKK5jeR2q6LuT0XPMLKA1v5zOxHqAHqH+pdeOoq2jU4y6+I45PVjLVXBazIZmgHNFxptljuLFzWVs5qo1
# DATA NP1pXooUemxEMZ5zK7FDQ6UwmTSzbceBOEQgUdKQt9jaPAfBLKuUtQi6unSH+HqL04iFUXo5SqbA71ZUkb5e30o2mIYqrBBCEj/q
# DATA 7aMbymztpBbu+pIkKu6u4LAcKUdB1ZT3umNGSMrNHfhoasKrptVK3KDZxYz+scxO3ub5KzTbZyJys2yhjE/e1nG4b2zvFIGj9pV7
# DATA pkzd6Dnkb40b8R7ZG/nuIpvj0Ipwa3z3Kl936aZKYwRtm/nX0hLPtBIfkHTuFf8ovYCfyNzeQpQSRzDBrHJPbBdn1YJbARAWQUh/
# DATA X2uBE5Z42cR8sMpcxS6Jwp7TWgSHGdor81FZGzV4vSpxWOFzpEFnWMqNFLuqW1xoAVa2pGKU/NpglkI/ENJloGBIx+Sl7a945RAz
# DATA 12Q07pPWD3MyNFCjRYmKavRT5TBr9Oy6NugxAOJn0Kv0ZTu/xl0+J/mgc7bs+Gsuo79mA/N2puyV03BT19numIlMQnsPz3O2Qa9E
# DATA 5VtZ7usj8fp+7L78WeuPTaFF1BGljZT4Pfwgk9xYCqSPA+egmEKtzCvI9EbSv5oHei9h1AwI9DfJmWCMf5L+h1tYVSAbHGaZzQML
# DATA 7QKsVqyaR7ItL/vj8wZGGy6FtXQdkk7N68nN1fdv2UvWMtNRqvNsPBnq3BqPRoXk1yhQzwEDJctH1fk13HnZhDbMLeADDKjaLS/H
# DATA gHKXQxI/qYgPrX2nSSGiP5Rg+yyI4TfhOrDr50nIAKB7E1968+YNCSxNRJWdXJ10l7sd6AKW6/W2DM2vOpQbTaVAm593Jv0O7UZt
# DATA bnAroIlMVeBynrjzqeJZR2l3KlSHKq+I5Z1rMlauBHYqnD4VrmwbXMJTpG6ygu7qpX8JdshHCvuSSiw+0qbs5VqdTHaqPrI/pAFY
# DATA BDlusq5yjH9XHydnhq2Wtx1OJRt7WPcQ+kBwzBz9qO8WnS+bO9NEnI7C8NaigcHswBT3uRM6QqHkWjHTCINFd6STzgT5KPqIM/0g
# DATA bk98QeNYEzHLVxAVxwDkLofqH+Y6j2p6gevFEYgLOCTzxioTHs8H0FCFnA77AflCBud7b3A75oWUn8hyDCKoykzwfWYVNMTPooKr
# DATA L6JgoqPEF07KTKTH+WDsmJAdJxRjy1Czl/ZlV8oav3dtV9H0Y0+GX0P+MSQG2DjAsqvVGbxgMmRY4MVFO7hAji+ntyx2cGSrSsC8
# DATA 4D2YJ7vAHkfHtPyLHGm0VMhbWvrXXto2W0gdjLo6WF/Spx11h9MBm9ThZVucQNX4+CwNnaV0U13iI3QH1W3EJ/Tezsb6nnIB3bn/
# DATA 6c4891A0YNxSBgw3DMFz5zTj/759OV3H2os6dSLIMDGvgpztAUj71DiiHbQ9Xvk5wqu98ZlpfoauW/E8BJjaAK2DDtji6rU2B0So
# DATA 4IfC9d1RT6NG2UtETpZndJH4HnVwrHjmokkj9THEShMZ74pSV1JRbMaVMbPX8ENb7oKrhg5IYZABxefwp1rM8tXiUmPmTtdavYz/
# DATA k/K+rXJ8urRFbanC8mDr2Sy9pzbsLQWv/OvrRZzTLqAMF4Pm1sh29QsV4KGYcdsESzzrA7EN/RudPDjtevXlHW/9/h5nIdDKzpPv
# DATA PXU7EU3OfrC0Uajw10tATOW5HWRRDwP6uG6qLCxuuvWRtee7Nth51H0/kGrdiHHIjvGnechTjUAVOFIFyEpceEMglgOyHJiRWZSx
# DATA fh8rS+DtBjQWJmAmpNQLJ9y6HHmWmZB6qSyuclhLOZVqdzogytwvVAayZRDoSLk4P8mqJZxZWe/S9DIH1dZ7oTtyA3Wbz/KzomZz
# DATA yBjHKA3rjCyzA8MPl+FehdVK3MFNiBLMoDZPV1f3JhQtMmKKEExOSI22FKkdIpnESwo32CVxGpQiWN3oa/SrsbG1vbG1V0/0r72N
# DATA h4/2PtcPNj7b3N2rqsZRTir5AHg2Ud5AIPcco6zdWjg/mc43rqrRuBRUMu9hsjcV12uz8LrOQ8E6emYA5uTbuUkr8j78HjIuwZAo
# DATA 2gcJGejC4WSpqTQ6cPMgLwPJz94rW4yek6WGhWHePr8MIfXKpRNNdUSvcKJ29n3eH82KdiT2IHqvslMUkB433koDh3SIEpTh4AFl
# DATA PbAHL7NNWVYu+VL54lDfzit3TcrLKTaOcXfCgiWW6znh5GIfJco5ib9xpoVKsUCu9Lyx+HS13MSwzhLeMLEkElSyhgS38noSDcpB
# DATA ingQWCyoGzfCvzyl3QLoamXBGFGQ1kuORubK515eKTtyzaSMCuenPDe5uIUxRwa5ZfwYfQeBfP2E31s8pY7ThR8LH4E9IUa7jXBo
# DATA t90jFUhzL8Xw2tQGQeM80UzsrHbu2Wm6s4LXBnubFtqeu4KOe3RaNn5zRq/wVHi2fg8XlPXYbXQQnLCwSQkcHYQlctWbnYzFIpj5
# DATA 0Gd1pVZMXkaOCFvmQ3UALytOcRJh2308km4gED88fLREj0Bv4V7ptYWA0pM2KA4ulhRLjkNl5bWFJbVqK7SVLMKeoi/N20BTCCMp
# DATA Ym2ELc0+7KvuYfn7ROXKF1gpSM/b8AgVXhTjSj61M3o5BZ6oltOlqjzRe69iEOdRdsockUjHiya8k/WDpEgJNZQuJxXa0ltmSkU6
# DATA IfSSXhbfaf4OeVxat5zz9Q9SsFH0T39qDaKzjR1UTHtZBq1sQlRyecz+ZmH1p9XKj+Fe6n+KFZrijftDUugHH1QNECinyhbqxMmp
# DATA mk3cNla4iUosqVTeLb0FoUqCpA8un0siSFmkmZM1CyXYZnmVoXRHRCIvO35kXjbu2NUo+Spgx51yyXAjULkiSZCwRqJJjFgVLsmf
# DATA i4e4dhIHJ1TTm4muPszRjwsMhnc99wjJyXIDRcI9pEbsruzOwXFR5+8qlYLz1EXzVUZvRW0UUdoo9G44AnmJHB4GBWRv6P/mwk7S
# DATA f+2vHnjFvRyHeZKNaCRiPKu6Q6PxjqOMGkd+xhRQ1Rjr0UqTQqbyXhZPEuwbuTBf/lH/BUbBwIyXeVOtrC/PR/1eQYaYFTLOToBX
# DATA F0mnOxkVJkP8pGiU3qa/gRuuGvbC9+9Lzw3hYZn2HOvgouY9x5znpXDBjsrydNuGL8nAFTd5RTCJ2X3ce3SfcyigRKmzKdRiCCwM
# DATA UClojlRzYyXBwF5zG9OHjtRHhgkF50EnLi1lAuRTMOd4xEnghZQePoHUZaEtalWZN0CrBvyVWPoBirdx6JAoCCvJWHMRyqrcPC9d
# DATA PMvurNpwaUEJG9opocsT83pXbNf7uB6Pa6pIjxdtbzxE3+yOGUU5kmI9RLMS0ZfSeeVvsiDhfntIXFlPmw+mvwuVi5ifSK8MNuUh
# DATA IguoukvOP19d3vbB967zLEN7nvIVeELiX9lNyNtku6ZNQLN1FwvUS5USqf8S6j+SoxNiztdU+3Nu/c+11eu3Vt/16n+uXn/v5h/q
# DATA f34T//OLcqrfxfRi9Tm7eEMvotU6pXy5/jk9GVywbmc9eTSb5I8wuUdJGc+8Cwy6iJbuPNOPsWgyHO5763vrD7Y/aj9a3/tYMW+j
# DATA QzZWzVSfjTYw885g9JTd8NDbSvWhik1el0qTdsHJh+tbmx9u7O6ZipTo60mv0Ar5YJ2f3uJHFBanalTeuhnWs8RKD1bvZLnc3PpI
# DATA fwPv3Rfqw1s3I5PTre5vPCIwfHtpdw9m1N5af0i+kA1dq4VJ+NK/2X68s7X+INJg2aofJo1JTI50xZ59Oxv3NjYf7ekGpqfDTvfZ
# DATA bCydbD+4397de/wBJtxJ71zpjQjJCIHu3sH/JoPO8Gnraj68evcOZhenBCVFPm1dpfx/8JTipO5KGMCdFf55Z6yeoDhtnETvrIzv
# DATA 3lmh7tHJf/P+xtbe5oebGzscQdIdnYz7yKMob5NK2kQ5m26+d/7ke4AaH298Fml7RAm/b93kNnvbn2xslba6cZ1bbXy2t7G1u7m9
# DATA tUumiwbOioI+ukVB/36f/ymeU+30xvTFVB6TqJU2Xkj70/wQjmr/CNh3eg7Y3x104E65C8DmK5i5jWl1aKGijNphjjg/P9zc3HDV
# DATA eeFE3aVnk95//OjB5j1ERKwa3v5k43NH9R/PAudmgJO5IyQ43WQzaq6yNBCcHO7wbBp4UkgWvmhuSS8CaoFkc20r25yqrW6ntYrX
# DATA S68nO3l3RhEDpfXTAzhubn13/cHmfYIi3JaIstI3CjxE4rxUiV4mA1MtNHMKO2ACAkmoCL/Wvk0KgPTJE4ocohcVE3u8tbv+4UZ7
# DATA fXd3Y49IcJo5iZttQm+Xx0KBPp6/Ga+BnFDzikrlqNIu6IzOmHvhXT8LEuZhiGVlW1/+nkrMpv9sN+igv/8uJWfrTKbRnE34AoHw
# DATA kqM2Go30nIPFJlMri1YjjX7sTaP2nSaw2h+OJ8MfdmYvfjicDX4I9GJ/Dab1w8F4Sn9k0OhJo3Et+47Miqr9bYZC/pHMws1znelI
# DATA tmJ2dNR/Aeh7mmM1DLkjGyKUXWJHIwkx270Ryc4XxjtnWwX37ibX372xwBG4v/1wfXMrVmxIEzPqsTHBurhj2h/YLT7s/d6wAz/V
# DATA 2e8U3X4ffgugyvLTXeSEqunZZ9ROACe1b3m5Kn1IRTJBQAmbNd1aO1dvCEuA1dla/PLoKwQ2tjWkW9VzaKRZll0U8FEajcq/IOmu
# DATA 48b0FrK5KyTHm5zuqQGYdjyaLIDXnK/AoPX/6NndERxPQViaAtnEF2gunLL4i8/6hwDKgnQFqMB9cXN1dQ7LJgDtfv7wwebWJ66T
# DATA ZTz5enWi9DmD2ZuyvnUPxOvtHXfQ2qhgX0S8uFNCQNbllw8ZdTyrTCtflS5+EWh9urNJrkYlSzBwa1lws1wwCwrce3No0mS2tvfa
# DATA 8OHGPZjH5xeeCBnZL5+3fuEZQn+PH6zv0HWnNPV8my0ZTFHIK5/GjlWIsGmPUXYGh1sfbQlkvGYf8YMsqHRrznJc0dg+6TzLTcJ/
# DATA U5+AEqe9+64zbfNn+bEiimZGDcgaDUprtYYyC47B0J0hrxsnUQpSsqu0GSgmtzn/9tzdJqUuMQRYyxLlLjv0fYFjbnabTrxUjeWp
# DATA wpv2Ua/FIwa6YbOQiF9yWZkBGSRSa0Afn9D8VDGPSnUxmqm4Fqwdd+UCpdJpqTLwymCFfQIEAfzCDeUHx/Kw4UrILQ86itGM0G/O
# DATA gIXZS/D6g82tdSBB+DJmr2tbBR9ouMwqvQCyW945iaQX1vF63GLBAgwqw69FvMwjNxjPPJ9XWsGna6TfebD5cHMvLKYgsy0rp9A5
# DATA muaTuauLFV0gx2sz5/5wVPeWYP8+wbiL9pAzENdoVP2V/sUf6Z/6mwrhitZ/7+P1rY827od1HEoCSh0S0/SQWJdrdkzWShi4ooWB
# DATA phut6FpQLTNfHKGrj/tSNf1g4qyQN7yPxG5pWFqQxNj9taaXjlSVZjBj4AWQOtd0JxakWkkVolSQRoqJrpXBsErRcklJqqyCwEWE
# DATA Kd5iM7kLx6YGNCdSmvytsL+K4jbWuNn8sJoS+nwxe+Jc9AithvYRduFtvYmwUz5nAd+McnHZE9SyKZ18LabeG3fOsA1yK87+Zan8
# DATA naDUQJdfXR1okXs9Uzbp8+Hm7u7m1kfh7d6ZruTgaql5+6pGkwzkyYTTu7uJWXTxajUsav3wd8DiaCA7A4Oq8yx6FmngZnznGo/0
# DATA grKvyFPkf3O4nNIEODC5D//aKdih+aQzoEq0OMa+lQlaJ4qX1D6Y3oMstmigYl/Nmnwv5zLNn3cGaVaRn9V00zgc9c7q1NW9Eb3m
# DATA jK0UHuU1a7gVZIDbvoWlI3+Ttcgq2jh9f2yvHOd4UsMPORcsf/YW5jLpoAMKdqx1X7aiO66u3j0bTjsvolpq4MMAxosrrCNzjGjG
# DATA SDHWOc0k+YFzhBc9m7bgJUIXGw2w4xLVJGv2qSAMnYp8KsLVFbTSFN3j/KSjHLALVv4SNmGjffX+wA+4c996B2shSCkRanRaiLli
# DATA X+ZwULISbGplKXaU+/iOdPuOrfKSU4oYjKB/ulvDMG6GmHCOHrDhicC636MALjTosaO89tGn1H8YFUvwD7hWOMY+dnbgKpyN8c9W
# DATA sqq21Ez/MhrS2HhKXeuNiUYsrziMPG2wGlqnf1bPEdlPOi/6J7OTsnoOdvEGr26DAFx60mY71SHqMWsanGsg22AqRReqN26tZgdZ
# DATA dgliYwcTS2JBgh5vU1U2bYk210iAr28oPOXYZ4WoxoJ+kRnSB06w86BH6eMQ3dwYaJZXrBAgTp4TDQJi+5qbQ1CtEB42uiB/4VAY
# DATA nDdUg8r6rOXLYAZR0icvVldJwa3mIVgiP33inc1JD3NxAKlEgS9fsn7//NyZjhLsaZWWzYsM2NmiMj133QbCc2/j4+0H9zd22pjp
# DATA c+OzPW8mDDkM8ah5cHWVwimVWuBZKPMWoyIC9ebqzfirKPV4mXYOR7OptsnTrxVrgPNGn+rE5OQSIWi6kKZzZ+PfPobL5X2QVD/a
# DATA 2DXio5MMphDs9HIEoGfcED0MUSVG8rKO6dTo6z5R95GhZ3YltFVKTrYmmD7xJt1IF1oNituwbw8ebKIRMTTkawp6wASh1FDkyfqq
# DATA 3OJLIGFNTdUUUWOfwAr+kJ3bXMi7TbCgB+f5wKjDyCeRmRHZLwNfCARYUx0BI61bR6RObisqwSJ3U0/+dDaaiq9tpklDcGhMfHZu
# DATA JfqroEuSh9cmsYpKSWEWwRVtTZ1PNlyXdTEIKlgxf56dVHVY/f0l5LidjS2kC7YYF8Md3j7y49JwB1jAFk2V/pofo/wn9mnZZlum
# DATA 8tBEp1KQnhThcGWaiPnqk63tT7eYsirJyp28hW/Fvur+QKOeNp2eDbu2IszSdbUiuq7FdBTfmPo70FyQIgmXFFM4RPXbVUobOx6W
# DATA RfZAaXMBbfanO/ZinZCTjc/uPfja1dyi+sFQlRJltyh/edl0IfFfHQ1mxbGbw6gKXVwLhKdb9lVReu8CHbRsB9OCnuP2Idhes4IC
# DATA xO8jHxbAjdrkatGSGhFI0dqY70aKuxU5YFQHtrxo1dI6EvhmmqkaRFlwg5V5wAcn/a6A1p5MCRbg6RtNOlS2nE6A5RxquT8S2Jcx
# DATA Jyx6mDbwPzeBkRznUspK0FH3VvchElEFV2jxFj/Kc1SOsneKXVnzCyv8xmPPY18LmbAoRjHpth06AIeymLZLSIOhbA37VUADhPjy
# DATA mCXGVoms1+00JsiLqCHBAfjbM23qDH6VJk1rYgK9uAoUThreI3XhWInt5FVwWGRQvBoflxev1naQSd6FO6SV/H06mpJ+joMxMVOo
# DATA VHSTgeBWaJVsk/dN90Y1wSjxMZFcadAYj8a1zEN41dYNP3JYkmOvWYCMOTvI/ZcemFL+x999rRxQin3zoKpQuDUZLO5s/fLru8jK
# DATA wqVHi4gvVmrcKzkuiKErjnsu6KjIoi2+m4Qe5s1Sj7O4cLe3sxGaRv0zhUneadnJCq+ENii+BLZXcSuyWMULkcfDo3KQwfrPc8UG
# DATA 1O/2dFSTRJcYvgW4V8vKAFjtfkSb+SZeWWUWoHgmEbMw2lFdTSM1Ibh1veqs/Ht1lNX3InERFqC5Ov5leR6TBexXJcZFKxOuFwCx
# DATA zPSrWenyeEkkNNTxnZYzldLWvf7TvEBKLVExjeK4c/3dW7Xy/r8Ox4poDpk3cLaI/e8CDhgle/sWnTKuuNtDPhDqQX84oiPo+ETY
# DATA X8DPrDnXY3YRF4fyc2jqpLozr/yMGa7+eP4cDyWk3nYuOYH7Lqb2u1U3PWXzHYRlf6jH5kLFhd8EQOboNGZj9GGr0cDzPzKQXWad
# DATA 8QLfscJLA2jta978xVx5Sib6jXvyvM3VB+yHEtoZzhMuR3AArlb8V82u1BRVE5SKTRdwehAJ2SPZ+hKn1G0iHmWZPT+tr6GsMK7C
# DATA Rnux2ykwHd/2WIIPT1x3TJe2714Yg5i5iibK1gmzkrmx3kCmG3un5127pFX0WX/IWlnRapFiltRaxmaHr+FuE9ruLmdHNY9pcHro
# DATA 5x6jPAP+cJEl7puJL2It9D8Jgn60tpEaCiAOCGruo4hhiBuIctfAPliCtpU5H0RsZqVj0G546/1447NwodRuocAQjhjYM6pPo8UW
# DATA +ag/TJwJh0a2mIEtYq+n7ionTy0uZNS0Z76A0yIynBzdeMeD0RnmIItpIM1buMvo6FlHAqbSNxMKho0g8PLzNVWZylUk2bpQ7iLw
# DATA cdog8uNFloTRKp5rcI6V/6g/Qln++6LWRVxqGgS8PMonlA1RfElKsj/H2c4Hj3c/D31GnFu9LdvamYOqhOqIji4GIVsbMZxGSmpK
# DATA LPpJ8bw7mQZv+TGFSYPM4rp+86sHgBkfPMA6JWuLaOiCVFTO1WKR6h4AF+v31gfBZlWn6L7IJl2+hEgb5kI5tWuD/AijIPtPj6cu
# DATA oy3OigZSYqA1J04NImCwsxdpFq87zomo+oeiBeY0B4179x88kAIMsyJvU7oDK2XO0WwomUU0SkkXnMAREKQzvQ5oRaFuapL6q8pC
# DATA 6M4Ajc7kKc0ItXEyt26bcjLqX+j80R5bD+a8nsH7A3cUzP2Ckfctp5NQP4qwp/sh/tFWul71lvcEX9Nf7YgSVY1YczogwVhU+viC
# DATA SzPWnW7cVvRGNbvO1dVLy1pLSu2etT7YNd5UY+ijBhjaq1PJ736+q/PIE03Tv7YfbW3v7T5+9Oi8Yg/5YMjhqXXJ3RU1f8BH9RNj
# DATA QqG6AOwgiQqWYgqHAyHlaK/Ve4OJirno9p5a2HoT0wzHfTM2UL2yvre5vcW6ll2rZPLChyxyRuYertLTM/cERVezvrf9cPNeWxmT
# DATA gd+2H2+tf3d98wG6k9s+Qd/IcVv0yAXHjredFTP0Z3D0bITBZtbvdonhSB9Fr0v7mIlTsJyzsFO3tY1r8sman/7UhLRWHcdwV+ce
# DATA I508qpRBky2LhMrYMVsKWezl8InNWwI52yjgnUaxJ11RbtENf5/aylzufaJJBudSoYx4lnjpGj61CwsTCivpQjTlIJsaTGdqlitJ
# DATA yqMVKf6thVK8zjn0Ro3XsjohX0p+jmK/33khhgXV2niPyPsFQ7g/WL/3yeNHlNi0KiSdy+oEwnpcBTDCJItoqQNyh55n5HxlfRtY
# DATA oqOqgUnnVF2zS+4Izu3A5Onx3Eaqbv5hCQCriLEpyqHrAhjnp24OkpaDQJ1J9xjtAs0y/YM0gLnamX4qNBJvQadgJqhVCHXJQfdN
# DATA 6xIki1GgUpBLvZko9RBiXFmekuoUGe61Vg6x43S1b1/UQ3WEAgiB7CAogluLagek9Xz1gDTMssU1BHxiU1uSMZhlToFzSeYwBh8N
# DATA 7cYlhyPaOotUzNAI69ECjBqwTzeRu85pSD5JbDFKHgHMPKlLyJerVA2HsPiDp8IzsQ0xzQWHV07QrSZ3DrvFRerJdPQsBxFyNOjV
# DATA k2F+KklE68Ki7Mwdah9ipG3JlBAomToHdltDO2KexSJMxuFe/hxhan3jvlzoVsowJn3Y57t7Gw8tGVChhzMEIEvNyl6GLkAEIsut
# DATA wYuml24o2n911Y3sKdtJS40TR2kdsBJt6dJgrbXWRLSZrCk62qykZ/VA+LKJWTNCyRQlbhLKhJ8z7jeTNzlK55nvO6T4k8IzdpZx
# DATA eGh6enrKIWyIhEC24piKDeDFxeKYhSF68CW8gL/lCIm8JFVkUGywsR0LQQx6AjaQp/JT+BsPnANCbLP7FiDo9ao2Rc52yocbH9Af
# DATA 53YMlsYm4s3KjdfLfHgtuT4PgvoL29qu/PWcnbPTELJzZzSxE8tER/1hvzguo2eOHlRuEJbHbH6IyO9LX4Q5dnGhp0ETxzmQWsQo
# DATA g1WaahGKEgwd1T66FJX4NmO/rCZzihvwKzURUpNAD5GQYqlKyO3qCjS+/nGxCbSwKt2p9YYgVDG4Vu1JF3WGehaJfOYbkcto7OhF
# DATA 2eS6wb+gcmJRRAvGzEMl7ub7cEKG5CtXirO2SlKah+Y/9eLSFkDpoF5yHN9c7GZy5tIxoVpCsOoWfdKSuCEnb08mX8BsR5P1hFTK
# DATA wxlasbhpFpfdrcUeqAz0NhbEJPfwEh2TphcU6OOZ/XwJH3fhoJ7oH7wJEZE/Ci3cvAUEempWeongTV74FiHN9ajRuCsv4Z2hknb2
# DATA 1FStW/V5kRvH3s761u76vT0TraQSnMcM4uZSQ1Jp6e3JvTpIR6z6XIRvuIi5dBFhNPKpxXaMiGg4y1yul78YgyhLEZIWHgSFtZ1N
# DATA l3TufPHEc6M6ecN9aS+iHpl3EenOJqTDar2RDCV2oueKO+GYDt+ry2+z/ZkyTGJVJ2yv/UmoOEIcnME1VE1f3yfNeTclbAaELAbu
# DATA 9IYg01ITmKv2Z7i6oi5XnbSIzlKVIFKlS7KxwxEDLqAikL56GvZastEK1lLiZOmBJ/2nFAzmHi330yXXKB6ui3vJqpH+grd9c8ae
# DATA 5o4cp7YXoc5FqwQQUTuIvhHJSu3bUHyOl5inERvdUeqJfwB8UTp+TPC+4a1SPvCwunztBi0j12uaqhk0IuOSfBsRRq2Z+ln3SsXR
# DATA wFTP4+s+XcS9wCQtClQPz0MFLapHjwytmeBuo9scwFtbVKHhuchSIguwSSBNcDGuIraZe9vf3dj5HEPKP3yweW8vzaroll7u/OMV
# DATA LivcyXBz2NZZQrL0addzoopG8vFcalm54G+SN0qDK5rhuLWDy7nYQtlnI7xpftk9FQVmZInKIyraCNNa1J9ZqfBjG+sIvv5IagZy
# DATA XbMthP5WyKXvpdxBRGmk2GcMd41+J0mf5sN8QigJH6pz4ul9tKdiUwts2ndxjjByrm7JcEme9jsDjrZWp9Vxw5GH5XFo2iUjHvV1
# DATA kThnrXO4SKizmuBbivVy1DQqxuLi4V1s/tAMQlIGoMtVLHDrqD+hIJMhFlySFr6/hLLzU9PyGr7epvhfmuyKdoINvDaGQ1d7XwcO
# DATA Ml7oFg+3aOhWLHzkDdNghwmM77JN0IksucLutqp2SbbgQgNtnrPhKD1Z8A0Co0S/pcliRVexkLDFZuQYmssm5qydlHrqV6CM07Ot
# DATA h4n2sjddQSxceJE4gCofQ0zKlk+ex3x53XR+SmfgM1XXtrhUAgxRUmZhh1aIrjADfDPDGvWpnhzq2FhGRQOCxM9bgX3MOCLWkLfH
# DATA DnyGI88057JZhlQ3lfwc1g3Kz9XRSidANEcnFB9CMecqOYB1UbNNkJVZPTB6HBWO0pWmTYej0SDiCq8mYdRi+hF7AfDU9I07GhCg
# DATA s44srI/CdEAbuzpJndkzx2HHMbiZs2FUOREXc7mMmdaLqq5N+HegvQaoxBTXTgg6g9vEuUhv+NuXDHSjKqnCJkzR80mt7Kt8q9wz
# DATA KrANcb5FnLElyjk3kSXLXu2PyrJImfu/CoB6nov6ZxFjlZ6U+s6/rFhAjlLvBUgGZ9gIKIa+e0XDuWxyoWfnBsy4NMFqZD0/sMmE
# DATA 1USeHZz7sR42Ql0agRZDogupHSN8IHbNiKwirkItF5sXnzxr6yL4y1IWgwjfonL4pTNAWejb/oHr0lZf7Csd6VchPNT9z/UbJ/yv
# DATA dAKVqBK75+MzyeLkAOMyoK5IGsWZu0f9LrsR93vwYf+on0/IlGP9lGxSavq1+UhicneiZIpPrO5arZCPZ0aRWeQDpdevLcjvPXrD
# DATA /F9KMTZ4iTVZKac30yyzZbFM+kq9cW7uakbR1FoXTq9lJ590cmypcawcWya2/1mOEoSf1yew/0c4bKUXgC/D+m5CoiQKS4K4n100
# DATA K+W0M4E7DwWA47xXkiBfhrAybqhT6pdOwE5vRJ/omfieryYF182b7gIkhYfJW/dSVn/NzgIkCQuB8HLx7qd5Y/J0MDqspdfSLDuv
# DATA Y+a/1qBzctjrULOmXwGurmq58BJiulo/h8owF8VY6M5T4S7lRLg2NRqbWNemkm3jgdES89hUaQU9MliW6NNRx81HjPOy0cVhy/bN
# DATA cEip4/ajIVTi+7OI8i7q++MYKrQe50rER2TR4HNbG35RR8e2Y8G0HgVVIG35SuhiL7XkyCj3IRKYyk0oKo5FPO/KxLMy5HOkr8ia
# DATA jNylIGWLXSqXIhUBDy9r3LCuVYttM1rp/Syamj38utwPIdJ84ZvVRxtbGzvrlkH5a71cXfb+Yez81oy4VeZFVkhTK27EHlSlmF7Q
# DATA g0J1RmE6F4qvSBe9+qDvUelNM3MulVXt4h5SVSl9tCdB+9HG1n03u66xd5RIyRdR7YSmjQjC0voW9JqQnhZap8HvCCkUgzULQuU2
# DATA +ZirIsPF8xxx1qsbK5Mh8m31DP1peUS1sDeyhgs96rW9fYn68svFmQef76djIpbsIfxNcl/bu6XW7F8fvBk7482VN0281qIsTJDG
# DATA WCLr3hy0975z6Kv5Gn//hmoDV2XggdG5enhAK3Fcpj4dLmeWbCsVKPV0wNpIQwgi7HO3/ijIixNylXpKfzfWJ09nCOxH9KZmpZVu
# DATA pZvMwJPD2bAHbDwB8tcZJEhkFbsoiDCOZtOE4IaaL6zAgHMuGroQMvaMGc3bHRmsli4v25nZUHPZeqQVCWVfsLRZ2cbKxAJA6ABk
# DATA tJq18juG3vKE3T4Xm49IQMheugwwFiamgDjVoyGMLvGZoM3CE1TkedlCIsWHKQWbfEf/4JcFIUwWLS+Orxs48eD88wEOlQLkbEGf
# DATA ycQDtx166VTfNA4B8CbGXvw2SgxVv0VJXmmZk2VzPK2BK6zlT2cwmSKxsJOIYhSUdY37GhVwFh6eBnByRE4XAHUHWvVSIMibqDI1
# DATA tPPPh7OB2WLw8oEj33cMCHvJbAh3M4Qkogx2PSuAqpbAxLGZRGGijCf0wxgvbBSogsp40ocjYaVm5qEXyc2cBaxjdZ6hK5I5JJjA
# DATA y5RaCFOhv/HSH84H5GK857YwE0Exhev8JJjQGpB8fVx1eRtUxpmSLlaBAH1SD5bidlanCywbgBdXyk/UbpOqq93G3Wi3xU8Bpwby
# DATA 7bRGPAcA9ke/v/8hdyI8UlrKxvjsbY+xCv+7dfMm/Qv/c/69vrZ24+aN99Qzfr629t577/5RsvpNAGCGWSpg+D/6n/N/fsW4l1dZ
# DATA zXW1uVa/SiLL1eb+y6v93tXmVRIQp0Bn4MhdrV+l2hrw+NXfvf7R67989eXrP3/1i1e/ev3nr3/8+kevfpq8+jJ59Tv467ev/wye
# DATA wZNXX+Ffr7549Vv42BKcsIv/C17/8tXPoPGPSr6qJ/DvX8IIv3n9N9Dk1a/xFQwKTaHLX+Fo8H+/gqe/fv0TmMaP4d+/hQ+5R2j+
# DATA 29d/DS9//urLBgxPqrCrzZdXVeUXmMSdK70RJZygUh13nzwZ3sE/kgFIaq0nT67mQ/jP3TvHead3985JPu1QXaUin+JL0sLRe3qD
# DATA hx8fP+/np5iACf5Umjh8fNrvTY9bPZBOu/ky/agrm8NyAUJj3lozfR1Pp+Nl5BPP8dN73MvyLlZb60/Plh+NBv3umTeACHPLxaSb
# DATA PEmLfHD0JL2dMMj9h9OzQe496588dZ6QU17zdjI6/D5sv7waAvPDxoedIl+GuViPMP3LMotr5mkIHQsJvPmvJ8/7xYyk52l+OBo9
# DATA S6jIDkjLT4/xbnMMDOl4NOgVxFKnxyBhd4C9JsUJCuB8KcE62Qnq1eE5sLeTJO8UaAiZjpC5NpLd6ax3Rt+OJr3+EBM8Sc5aEAxR
# DATA ND/B1JM0a0L1u49QZ45i0hH6qSQ/TP7trJ9Pk+ejAYiQd1a40R3yDJrkA1xGv8srg+ke4e+VTgH4Uqzg80bx/Cm+I9kU255A9yvw
# DATA 8J0XJwMa1e6Jdqk4zvNprD/cgka3KC74GVkU1We8FZisP2jyfWyBF4R8cvfOCjeEP+gk4DHBIoWEIqRMws9tUkG9w2EZQJc0p2f9
# DATA sT2bbyEbxEa78AJ3R/DgzkqHTxuOan1/iBcUZznGiIjduLsCfQw7z0HW6XeWB51DBstDlL/gcf9pR5APRyjpb/t5PsFzTH1ZrQrA
# DATA n35e6Ha74w4e4ESe+80RBXXbHcTH09HkGe0NNV2B+QhQccEsYvbwUwWfO1JQyoBijFYl/IIp09rdveMObOEYZWsdOgcoDn+DzDds
# DATA QPdrd++MoVme4LdwPM6S485z+GP0HLXEWK/wmA4AFqCk17gbJK4ipo4aCXwL129yvAOJHk7bFI/Y2WiGW4cfK4WXOrow6vjunV7/
# DATA uZk3k4bCx4zD2XTqHRh3Kz4AYVUNc5jD/Rkz+wqgvV7QEDka9uBUO/0tsmkrMFfEc4Z2BOzygIF+/e72JBn3YWKzMQAJSMvRDIAy
# DATA Gg0Q3NcR3Pc6g+6MDJ9HgxHdIvIOe5InRO2T3qRzihQHPQgRwrBfGjmS3ijnrezlU8yLCDcRkIFneLZg4mhhphQ5lDKpOwJRv4/K
# DATA dIb6RfBPr3cFEe7unSO4EiAmjt0TBdhlgwK1x3zbwH5NxSvoDxreVXvvTMWUT8Nv1omy/3HnZHwb5f7nne4ZTij5/36ZXGj+vGtq
# DATA 1itIlPA8CS8Hpm+G/QO3/wO3n8ftGS0vweTfMo+/HIufz+H/B2Lwb5m/L8TeL8bdvxHmzhhpL18z9P9+ThAR/Pm8Eyj9qMgVB11X
# DATA bJPVgjAicXfFP+0lo1zTMcscHUmoJawd0IrUM7JFAoJuf0LMlxSBHiAIPCTSKBZckFpukHcmVDTgBJg2YNagTgwYFtE/yXvJ4aw/
# DATA mOIKkD4WvGSY6eMCPyFpS81PrQBHMBy9q+SBwhcIWBwYDQdnjWRzqmS4LlYnR46PgAO2RRprYx5XokCnhxyG1JQ0RdyUZRIL8KwX
# DATA BWVMSnbz/Fnyp4Ar6BamjBTH+WBMOi+cZNI5OsJdQoGkc5RPz/QKPx/NJoZHy9JA0imSyWyoRc1DdKvKJ41kQ0oaIUhxHbMxSiso
# DATA ZyosRBwvSIaBBlisYYRCEpCHAtt0BmfTfpekG1hbPpmir8BTWEIH/TiUEx321T3Ou89IdUomIlKfOpP5bz/6PwpZK2qLyb+o6I7G
# DATA 0A/Jk9aeNZJ7uP8J2fcptwYs7AxXLn3hFzjV5zhEfgI7daQ6Jc0tnPVOH2jRIK+THIj1UlBQZtgOzczhTExps+EbaKEhklAIgiDW
# DATA +O790emQxTwEJPuwdQFj0DfOmxrjKTcpUAiHqcIpRwrXzRnRj0cFby16L05IxH+W52NzqDvdLsr+gxEehm6Xnj/FjvqYixFTPBEw
# DATA gXtgP0Uj2RpRuxntGjTPJ7RlCEt9orDTMU74OFdEAtDnIVKb/pSXAF3bxwUgNgPkJjT//9l71yZHjvPO96uUQ5bZLQIYVOHezRnu
# DATA 8CZxTVJcDiXGhsgXBaDQKA1urAK6BxpPBCXZ1m7IcbThE3Ec4Yhdx0ac856SRXtMiVTE+gt0fwV/kvP8nyczK6twaXRPd88tJZIN
# DATA FKqy8p5PPpn5/6nWqltl9ICMRSTxhAIzWTHgyUuuIN+lGJsNUClkRLDvry8djIeDLFRCSaxPsPZDRLHivYHOR/YwoEgSjIsR9S2q
# DATA utJ7cFKMf5Mqpaz9S09zdhtsdprh7Ggm35ixfxlb/wpM/bzRRPb+9x52pw/IfPkZQDldrqVluvIIDz0ki2c6GpW7Ec2F42lykI4p
# DATA 6OEjhPtwHCZUGw6qh1gpOUrg+jk4DpO9cnkWzqJk/7A3HdEjconssv1D9F8Hfmv24JZfaTY8+QVh7R9iPzt1+SflkyScHXSpBt4v
# DATA U9r6j8KHEkw8oQYSzw9BESgvsEmVbL2oPB0MKEEHlSCIxo/CgyHCecj39EEd4UZSpsrfuz+htnsQzB48kkpSiiezxbwk+8BKeAJj
# DATA zUOOonqXvrMifx/245SG4SX9zK8ejKIHhzRaHE3KvHXwoBcBbn34U2qd8WBZVu1LX6b5KRktGFcP6vXZg8OZGAcHlBPUZ3p+xcff
# DATA QymBA3/2wEtpStP3rPxbyWh0HpN5PqcpvfqyKs0k7MeLVP0sX0oUAymP8onEqdmoHtJUKqVwZlOmdB8WsvEAExiVJxXTxHTuZFce
# DATA WtGkbmqSys6rleqggvoJW6jYNZ5G/dtYvP7s4UpCOfl2AFLFVBAHVDIYVfoPp7OwR7PBg0qjoVOj5oBUOQZkIKRlsgdjjEDq0fxF
# DATA rhSFa1JFChd1hSneuxhTs1jmrz6kpo0ac1ArFCrfRXVfftZ1mYrmkcSD+uu9n/AUiYdxapWf7VsXUZTTz/ZX6jDPpA/8avW7uUrX
# DATA pEq3oXbh9fu7t+Os6qLmVlpWxdWVraYTUYh/yboo8VfRDahpHqqo8mepxOXVToSaXTkdJvTloPooFxzZ6p891JGrPjIZYuWC365S
# DATA 2FTZ4p9FB2w50TD1iOdHpn0fJXH/8Ii6oUqNU5ZrJtWq3F3hJJlnNnUGHEwLoRTbvx1qnUIdgO9A5f9waxnp1PmVoKFDlQykeEVH
# DATA NIo/tANuVavmkapXqdMjj4Z+aRiUhrXSTHXh5fl0Ro8Pfen95HWYX8FMloBK4ENjvBvP9oJKHa8uNSuN45NSo4Iv+9SjV+sqpipP
# DATA 9g9HZAlRlYDbFRGQX6lLYIZHqVyp1hr06OE4fKDS4Dd7w0MVqe6U2ueYElrjSAe7Rc6X7rRUo6gFnPGImt8+J2oUl6CB7My/m99c
# DATA kzfTSzyV6xRirRhg/kluGY+QwTppzVZv+CgeH5XS4yNTa5i5dmi1V1VBwsV8+kjmxCXeryAjumoqANP5QZUqcgkTpj086ZW9Jvp0
# DATA ExEZpOyQzq2rxYGL3eU09s9PomjCNdmvNApV2a82TLdism1dzX1UYe+F5GVL8rIueRms5qXOtaBKFWLtOERziXyCuF9g6wH/kYYX
# DATA qKGV/z5id8i5uVBsp5ve7oUycimv/m2YwJ8VTY8DY6kcFprlowq8QQ8h08A3DuIHUf/wZ2X2wVC6D9Eoyz5K+RBsD8ppZPSGLtp0
# DATA C0gnhyxD0EOEgicfVcikmerOsSx0wibKLt/r0X/M3jf0vYvxJD3wB4lH/27q37iBcvhehSwHeg2nlbtYbdZkRVpvUEOQuwfx0SKJ
# DATA jCGZXe2F7A21wqm0gyRrn0hVpc2vVVOJ8+tCu/C8L220ogz+QtY0qlm15rvX12n1MHdI+Sjs3JjsTKXue6X7a9ix5Bd51Bnm76Ks
# DATA Q8k93KEsk2hGs8K9WonqORXKXrVEJUvdRhajR5VemPQfWiOLNeo0eagv1sJ0kQxwWPwc+2K7OSrv9WYHmP2Xe8N41F9NJt9Sgfu8
# DATA VBkvaFL60DYQ+AoFhN/tytORPDzB9n7bGuisbVPrzecGdbJ1+rdG/zZhWhXKietnrgDYZ5dvLhsMdTPAIJBCbyhpPpjMh5Ine8Fk
# DATA 39Np2VQSwarV9qhi/KbFuk7dACULnYS5xVPWgGSgGfgxtGLUxweECF+lNci12mjbfNWzB79WFdcpPfF8lzpKmal6HN295FoJ43Me
# DATA VeBbMNZecJ31Em/ixZxVE1GPLRUx3y7QAoO1LZDDkk2FD3OdlZh7dj/vqTq3pQ6olPH4UV83o7TaQk26o5MhH8tEb3VAkzLuRXWM
# DATA Digp86VJI4+EFdn+nrOxKw1tNavmF0i3on2Rayztup266iHuKvMCjnpL5sccxQ93MDcKcxTqOWjeFPeih3aWFOdjujnq5iHjbkUK
# DATA haaXR5YRZaJe3WGYkGe9ENMNmg/uUElydcMz3wJ8g0232iDsMSXfX3vV3Qy0fCy9mTUwq59SGtwnRw8LfgNqIOFR0Tsipu2WumkK
# DATA KJBJZJKvM+3m6qRyQ9PshgXbVreklbG1YBcUu3AxCFSQnkwK8ciBb82z/Dr3lNIUsowuOm/6YTqM8hn8k2Hc70eTz3IN6M8ERBhO
# DATA 5o+ouT00frAHbLrbcyPMD7L31c9p+nZWtjc17ILbLZwsT+CGfoS1ESnlQTiOR8uDN8nEmtK4XPr0lffirt5D//50Mv30ldKY/nC4
# DATA +TZPedmncTgepVY2BbvXR+VLeVjwShWdVgV7Xb/Ty81uuQmrSdR5zfUwPzpyjAM18clCrNnD/TqjcwcDsFjl21ksrdZn1YEGxld1
# DATA Q86twTOV3fyT1GNn3urCTHRDdajM4tGonExPzreylU09j2am1HU3Ws9+Qidu2n9dddBzuPA4vGIreMQ/6YKjLnIUzlKyStQHewJt
# DATA 10AemOfD0rwv0zLOiwPEJjeO7lQZ59tsrUcVikH0kHty6cAP/Ftln8dGy0dkGQ1iM0wX89lizicbipklcyre7V/Gss0aaxbH3ML5
# DATA NHmoh911tqzUaN3RmQr96D+No34c7lkmWpO6tf2HG50Otqeh1kTfq7wK+daibJLV0Ykri5zGwHRXssmuMzw/3Tj/LDTKGmaudlbm
# DATA 55PG6dLgvprnRhcyxrSxujk+9svXTyFrWGzIzxB3zJYVg2HztDwYaB9jw7JS9IN37LmUXT2DgvmszdjVelGvcb3gPCxpK3djfNgt
# DATA I64XHtU7WeHkJhSBuOnUVDM/POye+p2Ty53ImvkPd+RUlUy6Z7ykmZaTqL/oRf3yeMrFIl+pdaxbE+PAv1f63oFs+qAP4QDtJpzE
# DATA 48xllI3zh7woEq/5RUdDTvnotijNsKQXo4oOD7GPuTSV+WG5fGWlzuoV2ApQc8MuzU/vm9lG8aZHj3IrhnrXFnYI0h/vwXg04bVP
# DATA 7Ms7uHXr5OSkclKrTJOjW0G1Wr2lNnhhA9Eb0we4sepVvWad/uFlX9R4TzYA0ne+6ElHln1P+Dk/wOcBDUG8Z6pWrfXrHWx8vPMa
# DATA y57wbqH3/abnd4a14Lj9g6B+7FeH9N/2D/zmz3IPD4JBbVCThxHF/KpoSiNk9OSJbNNEnibznILpSO1v4xuzzVhUcbtL/ML75rLd
# DATA dWrzk7lqLzofZDt6zB6AqM9r4UuzAc/Kkk7Vq9cbXq1T94JGdVSrBp7frpVr1Zbn12v5jOk3+92oupqrrZpXa9d+7LeaoyDwy52G
# DATA F/j0eLV9TH/fQ9CNapAPKhoMfM5jni7c5/R/p95oVBtRdrFsir628lKE2vaP64E/rpYDv45XljsdjoyKiOdLrbjkG4Kg6gV1/9gP
# DATA aiPf971G+8dBp/2z9+u1jlfzqfoE7ZFfbZXrrR8HzXY+ee1eJwrDlSBbDcqVztAPquNys0r/HONjnS7X6u2h79PlRoP+OaaPhZh3
# DATA m91qfbAu5vWNNVVtX6SKeoATig+VJ/hA1fBDnt8fqMZyqKe2B99pNprdGi4Y7xM9wv87NAbN6pXg4DuRHzWi1qHysR18p9FptlqN
# DATA Q7EwDr7THfTaPTzBbmf6ud+sBf1DWd4/+PSVe9HRNPJ+9C5NFz4Oh2R7lu7y9rGUusJyGiUxntVd2k63o3uqYLclmUxZl34g1qQX
# DATA 5J3ObTEEzO1mNFLzm+9H1KbjsCRBF5bmDouOMBhnpValfnxSaokjjANWO+V2md5v9W/RTDUfYtFRbpt5qmBWH9A+9Pw4kbtrlrMq
# DATA xeTkGzD+9GLsJHp4geWBbC1APIAFs0icVtWLGTceXLTFjRh5r0B1ozGbS21pJWnnGXfKs7dSx9hsuE5L5dFqW/8pmvqnr2D3HnUS
# DATA cW/OO8knvAHS+3MIl3m375gtkJXPF1GyvMf7AqbJXrpv3Wtuvpsk4bIySKbjvfXP3R2N6FHrWbWX7y+jJUQe9TNo4RVsB6TY8tzS
# DATA e9X79JUDO4LjaIxT3gI4ez+c7XGghkrOwsn3o2XJG4SjESr3vvcQwgH0XwlABPl5T9k9iQTY1+9SVu9ZkXoVWmf7h4ZfzBwXeuli
# DATA NPJe9/YkFpVhmOJl+3RJXaGg5MqBFYEDD0c/RdOAZf0PvUc48twbUqzUGy4SIh5/ZKeaD+dLshWU9qF+PJXH9Q+HKi9y6U83pL8k
# DATA 8UYtmRzFg6UGZJlswRabNWkZ4JD4aiTD5R4mz/umKCJI4f753qevfEc8v5++QkFDtCgaAQZbwd3qdAbdiG+HhSCH05ONYYoxeuEw
# DATA J4vxXtzfz1LzwWLcjZI9DvNTyAvSrxWdm7lH+2oT6Z7IwiFw0cWgN336Cr7eouYcTw71MRc54/JKFvtFguj/6KP3KrLj8od8PIS+
# DATA QwXOewNafD9BOJ+VvIcI+BEKQx4N7YYkT789ilh349NXQs6GsILdf9C+SUb4puOL1kQxxqXeKO7dpzaFracfx+Noupjv7e2jjSNS
# DATA SXRMRkUWKQoHhHmyX1VWSFSwvqFLAbMJvNzOp+kEG5r3BhMkHGWDB1hQbwzBkLePKdLvKc0WCiNddMcxFWTJi4652O7QY/yxAvUZ
# DATA +vuWbMzaU0XNAdF0nKZCPwYnJJ4v9/Yp/AlueKSi+ueI3k/kwEV4HH1GkazQg2+HveGe2vzJLxqR0ZyGImrHvQtFCF8Rn598pt74
# DATA Z9IDxin/3eMb6I36uZ98pkuJ8h+746EAui/hy/Ula2by/RUaVUaLfpSqaGQdIv1K7zOb5OZ3tYg+Stja+oao3eNGu7eELqh5Jl/5
# DATA 8c7XqWLek+RQByOfcd7o0aGO6l72+Jqy4fqC9+nkXEVW6c87ZAclQO4io5qmtnvHiAUoxbe9tbcfeD+pVPhzv7TuDlNQZAGnSCbH
# DATA g7tXKzES6VwWoXfLnjHZavahL2Z9vZk8t4Ff5fsbatv7+j3uh/KMhMVb2lO1nR1nQsmgOI4q3MIfyb/56m0WvPJ1fPogq+B8S6qL
# DATA jX4ymWIe3lyE8jCVoQkFhYhAVmyAT19Zt5PPjhb/LhHjjxIBLgYJPqsP8rvuieXbuirKJ2/sOqpMkEyN17JftkX7QMXlU0iBjsn2
# DATA kNpmorCp5mzITx0BVXv0V7LvJkc0GYTp47EZ75n30sVCLdOtZUO9OjQHKtbXLFSbrN6ouqPzB+aqGaH5m+rJ5QYa9WluxcYY36K/
# DATA F7t7aZrviiaqyX7OZFZC5pBfl1z0/uqvKNaoENR/jffoz/S96UmUvEmZt2eymBpCyiJu+pW5p8lKQsK5XuPEBN1XPfSsBoFMzVc6
# DATA umBXDRZvhAgQXbc7zXxssprIadn3/uIvvD0dtdu3dUwQKQ7IVAGTb7dvq6Sg/uIWWdajN/8ZR0GaG3/cl7S8+qoUlDJ2sHKos5+/
# DATA ZOYOvu3LHVmwkh/oHavZiKQUj6QMcYMJRH7bV/cUhg8Ji2spxzBKeeCgktcluqYxcjtCW7QqBZJjynFrA849RC9CHFU1pUzWgezn
# DATA axxuVBbH3v7tO2wzfvrKO+ZQGJrJq3sw+z59RZoepf978p3ngNzc59N3sK1uL9h/FQn+P7+rfEr/m7ylZ8nT6ZxdrV4493yasbwq
# DATA AfBhMwqAHlr/HjKebuVvzd7l87v+/R+sB3WEdniuN5bGLTPA7ECmO5jtDmafdzDbHch+oQ9ke7ntxuoc9DN9UNt4zvjn3AnAkXV8
# DATA +96MVfcwssV9YE306e3sdt5WzOfknq3z3M/LqcbzhFtsRynHXzzOd16jnrbYDPUiGaJhVirast5lreDJhXDE3/IH1YuLV9Kke1Nk
# DATA rrxpOenpaCg/9p0frqx9sZlK9kDh4L/1DH/hdHAGzO5w0R5QuUMPhsoL9lAyX2JTsXl+JroB6TDkE7G6RnlqwwVNC/k48qJL45oH
# DATA r66HOQiF+TnHg3cpxdOk4v1wFk34nO+Az+7TQ+owP1dWj8IaotZRnfRkGwIDn3A3vRmsBgpoonQDdlTe8Qo+bq0jwOeJOdpkLZCR
# DATA fYRzaUaG5y9xzBkVDqe7mQzhfbgw7l5vgsusfiTviOmnxQxmQ1rxYEvxjymbVNMBnDzUYvqw1FSzIXN5yhIAg0VCVsRiVQ3hxTxs
# DATA a0Jw1puz3s6z3vI1zOnrOH2di5ptGw3E69LduYctbJYcBF4D3yaE84wCz9PTeNs2XGJ3n2fL1eUsOV7/YPsDiyJqS46+xoWNTkjs
# DATA WPYJ6ExWXsC98f5r4hPVDXDC61EoJAnNPGe6q+wKe8V4+0elwZuItBY2JZ83ROHiOOT9Rg21mSSa8e6jivTstziOhaiKF8JUB3zb
# DATA IaL6KRNPc8FEs1ZpXmE0xTNCP2svDV94TRytKlL6HhMp89BrU+7ws8gFePMd/yCovnZrqqzC4j0NdU9jyz1+Vd1EH7K7bkm0sqQo
# DATA W13nploFowezZjC3JY/IbOAn2JBIxvRe3hOs0qlWQzF66aqZXZKeJz7mF81onJ5LDtySIDB/Urkl67R2KNklvUPNXLljGZwhJmRW
# DATA B2BLU7HRKM1+QamC8IsxKN+nwZD6ZzEatdfaav8YY6MJt3w2FM1AGydiR1a8u/2+x2dilVmQ6uEzsyG997CGolQ9MREwI+0C8uvi
# DATA 6GWjVAxx6nHwRuzCoLfNFqMR/7jAMiwN6nGijf8fpZEo74iIjej+xN2Yslik6rWIlK7zWLBNOQpklsCwYFMaPRHmNXGKaSElaSKd
# DATA n1a5Ynt9BAF9q5fDGNiNWC+TM407eCkSLo0X32q2B0BnODvD+TzDuWAgOcvZWc7bzeFnQLHyY3obN45UNPPCvmoNmdlc0GzE4GJ0
# DATA 3lgR8X40pwKdHIm0XV56Udhi0wHGramSgMyUEkUPsWgkF/yz2K4opaC2LL42rLH+nBZy1o2dYlwTl5kRqYQFg31K0FsMJboshj0d
# DATA DLD9CzJ93Bek3nB6Qj97VEIyXHJeVzxlXEDSkmJ3jHEX/cx0wB0D57klXyk+K05OftCbh+zNvJtguBqZkc6kyE7ae+yUC3tk40BI
# DATA 84R6rCxlGHnLPGWQDdGMTA1HKW8Xg6WDJB6RLZbqXq1PhTek3oxLiZMpp3wohAmLisONSKbTkcydxIjR/rLpmKzGuVIXDGEV3Pe0
# DATA UsiWdL4VLrkn3p5QlKG4KlHGOo33lP9xEEWUrH48YGk/mt3BUIPAIfYwYh8CVau5bMFgjjL9gqaIX9gE9D5mnI/HnEIEyJYVs2nh
# DATA GKSqqBNiLLruYimVejlHfcYm0S2J/ChK1yRQzIpcFV4VVDVVnaxU9lueQBUelWyEJsijThKtM2JRpCVtR4IUF/ZjnL2TgU7sVCUm
# DATA SbX3I+i/9CkTyS5k2w/Jh523IGOCn7gvHlftUmbYGWr3WN4p9qSeSmup00GcjHlxZN3clhP1MeWNzMfB+p3hGCmZSUZtnVqQsZ6z
# DATA xe9U/NdyP+UHV0cyBdT0PEzFFubeyXtfi3tS78qwBzalFfLb+JCp8dxn8xhTAzJ8qaTDxTxGtxEmrNM1VsqTrH4qHQr4UuI2JgsB
# DATA 19WUYmNq/3IyPZH6iVZCTQR9JARbdYLfmnL4c+yrRG5LW6QEzeBK4K6RxzaxSyy/Aho/lTK2NMQjA+lKeLqQUHFT9pGNRBkmKaQi
# DATA xwFp7MgIVxRkc90wTxEmy6KarJlP2LKylp0vNvMLaO0/elQyDJ35ESC/ydIm6Px/Z788/f3pt6f/cvqVYuR8dfoN/f/Ls994p/8M
# DATA pg398AX9+5tVdM7/oh8e002PcT/Db745+/XpVx59+a2B6HxNgcpl/grQzi/Ofl3yzv6anqNncBvoOd/Sm/7AGJ+/pR+EqfOH08dn
# DATA v9KR+RPd8nsB9QC241g6z8FsBp0yji9Rh9OlP/OcaPZRNKVwkrinTbCK9/aD2UjG5xH3iJH0DekwnlFvMbK8EbpzxCriLMp8Btlc
# DATA aDoaqfGJXqplfrdCdbCcqMJTLcWhdfLzG92D3DRYZ13JXB9eJ6s65laYdNnl4gMj0Zs2d78n33lEv2LCDo9ralifqs2tGEwdYGfH
# DATA Yrt6xA7W3iO2PlE4pczFyMYvcg8OmTSKcobpkMYTzkeW20/nmKkWditrNCeCMIdS4vkKX+f86rfZobmmZT0tzM75yXCcHWcJXIcl
# DATA oIE7lzQAXhLn5o0N/tcy9u809F905L+ZgV+q52o+ZAyeZ691XQeMx8oBRvHkX70mvasgD3rdeKZWElXhUZ4leKkC30SSNanKm5Kn
# DATA JLC9ZLicD8ccihww4QzaFcGjiixbiKSOeMR4mQVWaqGSPkduz5V/Vo7JDcLjKUYFxZrRMcYLBG7Cwyk9qC0Gda7uMLMXhFgE3w/M
# DATA iJNwMrfdYr3pzDF2HGPHMXauk7Gz66iy0zRnVyv5hk3+y1j8V2HwO9qOo+042o6j7TjajqPtONqOo+042o6j7TjajqPtONqOo+04
# DATA 2o6j7TjajqPtONqOo+042o6j7TjajqPtONqOo+042o6j7TxLtJ2gEV6WttMaNAa954i2s7r2vBNzh3NX5R52ZXr8rmYzp5DWqBdy
# DATA vd5s57k5UdQeKLARDjdS9HocaK3JMiA9DjWQYFgqw6838xCfGmX4GjRSq+7Vg6oHuo3f6Iz8dtULmgVqT9NvNNrdVVJOvebV/c6P
# DATA /U59WG8fB0Fj7Ld8r/pjv1ob1lvHNT8fhV7Qr3e7axLRaFezRPhBxySilg8g6AT9xiqxhzLWq7eCocpFi55jHlih5zQvQc/hGmvR
# DATA c6jy5+g5jXo7vAw9p9GPBn5Gz2kGTb/VN/ScXrs76Hcyek6z2fDb10/PUXW8zNXYjAs1Iejo4TZ30zpHVY3HkVLn+KTUZksqt8bU
# DATA 6A0PdybtFN+mHNy2a0tMDHUXjhZcDW7HDnEVt6Mmmm1jrKKMD3knxzDsT08Oqh68G1VPl2QO0MPtevUV2u1uTPOWrJ/kcr1wU26t
# DATA TIbzAgzncMN+gNXRSlGS1nlqZd12S8iqq1FDm24oWc2om/id70pVfcZmik+utM+xEXOZZxemSoyevMAKcZQdR9lxlB1H2XGUHUfZ
# DATA cZQdR9lxlB1H2XGUHUfZebkoO/FA7Dese6DGP7S/Sd25rUZMNXDJbyWui/uHjyxMz0PJN2TGbQ4Gp45MMK/SE8DvfPrKq6vvUJX6
# DATA UA8o6iWrN2a3qAMadBfbuYcKEvQBjnFJy2dTfrTk0zn6rcUoVbz/qs7AW4fS+OAZypoqlIlCWd9AP7y+bcS/oqwwNrNJKi9OVeYP
# DATA 5lmaqXf89JX3rJN3JhnUXaoUyES3cM7HHUF3R9B3PoKePxDmzqK7s+irpwY36m0+C2fUC3U811pscRr2/LEALSpzmqmlKOHbuB+F
# DATA aQ7dwieioWwJchGPNCl1Z3JOWCup8Fa6wmnZXc+gcxJYnxFjOYvzKUlQehVcqDPR4+uy7CLit+YwqNpltapfr2xXVEH+pNTglXC4
# DATA /jHTMzdXeLst5D8jDsdEL06trN6s8m4MYpZGl895jXfrDtN92k+tKLTDosThTnRoch+Lu24SdFddKof1ffV5891yvJ5V7vjT5ju5
# DATA z1Uys71o833Sb3P6+dMWUXk5aKrl3MUOtdXcMcRs0XLP1QT4z21Z1+wXeOu5q9PzAPmk87yYZwWxTXbrm15ArGquecmCc+M//uF/
# DATA mHQUI27l/4wlStHnjMJZpr+qlhJ5T1qygEQCbLQpSzFMoATPWtRQK42pFjKUKZzNqE6yvi51zGh9NImdzOX4P/RY59A/0jq0rFXN
# DATA ix9aZPaEKrc6LK58XnbLzE4+66aRHaw2jjNcVkkxOaOPXtIF9gVzTaF7LRBAUbX1QkWUVdSLFtDf/O/NBaQrvRTPuygGqsipLqCP
# DATA T6bURhPq2Dx9yi9VJgj1SYsJPJE0JM0q3rs0ysPIGU+PRZCC0sCCAxA2OIq4W0UByf5hVU6RVrdQpfXkpWJScGPlYrqFixbL3/2v
# DATA zcWiuhgpFZED7U0TmoyYljNRE2G5zNOcLmu6sq6yfPJmIRpWX0wHUfAdUB8+PVFFlLcjWZqdzeLcOGhdjucwop+8lOwU3VhBZf3y
# DATA hXu432wuKd3HS1F9EiZjj3d3ZV3cCa4JHKd/DC1sKpkjKhhev0BfF8lwP+mLlEbE6rHQmY4mgOBICajZQDdickc8F00O7I61f2bq
# DATA xJOXT5aMGyudJxmB/p9/3n0EehODbJTIkGDpgI/ZrqZ4JfeVpc1NKhyxennojRc0/ozCBPvkZpBPRkZ7PxbjUQ0wZCKBYSDNBiX+
# DATA 5CWRi+7z0FT+ftemcm86mHtdVPsQpZN1axjju5RFY2jZQDOmRyMPJgesCB32fxpif46q8SkKK2F7PB7HI5w3QE5BpYIs9c8XsajV
# DATA QAWRhVWkALUi9BU0lVwyLlVAeSNQPJq2EWiuSHbf+WCqfY9aU4hnH8onOE2EyogBesqduC5YJfzzJOygl0PcxcG5nSvtEq405zl7
# DATA STxnF+V1PxPqjrn9l9ux3TLnpoF0jq2aZFEesVNrI7n7GVWBfI5E087Thrb3PV4HxXu1lVw5y3utjOgmovdqytVtRh1bnC+YBFU8
# DATA 30hiszOpJL4jUYM8mRrHReZkUtQ+5RAeA8ptZP6ygi55i1TwpZAFpGCwM0KSkBa1sNfUGqXPzXUy09O8lBb4B/B0TY4ADRTAuOj2
# DATA GClwS1lQg2+UZtaBkROFWZ2JitpKoh77TMhinUtpYd4D69vDRlzobR7n6oNsZpPM4u2q0ESdZA1etAt1biGHKy+T8WgH4cxHZz7u
# DATA bD7adc2tw7p12Ce0GjcaqdezDvu+cD9tpeiMePh0SBU3QQnnvT+oXnxsMLfMqX7K8Nrq1pX1wmwhKVse27S2aC9v2Ks1m+4vONoL
# DATA Swmbnsq5f3M+7U1PFN2URTfrpueK3rOiV3DjymmuFHiTFWKK6tSP+1wfZKHp9de0fKUqFnUv+OWy51RY4uqcqSadFxfBcchc8/ds
# DATA i8rT3Hvq1G2bSlxm+tU7UMR5U8F4mWtAzy9CHAtNcyahztDTp8pSnY7st0QzPZ7IjJNN8EjPpAxEktqPWa1asKlAodEzeO4t3ZGg
# DATA b7GHZ08JhPAEwJjs6qlPYIlL3yPrjn1xLfO+cooJhLuxQKOeuDVdLbhs3rjeaZzVtWxvITieuo+iki6U8PkM8BfHSrbggCyFNB3n
# DATA 2ID/Q0H8vj39hv794+ljYPgee/jGWL5vwfr75vQrQPlW6YD/+/RPTPz7nbr78enXHoMCf3v6h7P/6/T3p1+e/YKe/YMK9GuFEPz6
# DATA 7Je4Rr99e/aFR19AJBQQIMiEiIM8B2AhcwP/5GCAz4PVn+u7B9EJ2Q48iZ6FkK5VEAD06uMB5CO6kOzSGBDq+LAqe1dhdaddZh6o
# DATA 7rmrOy3dZy9m/Bo0IQ6PjIye+E+i+WK2FQF4F1IXXn+RYrMLtWcHAMzZ+7qXuGn+32qxXB/9jy0sJqxkt+bqW5FnfitaRrM4ImtD
# DATA 3/+2uuBBZQgI7WlyxRhAVg9jJPRizuO/OqNFTcyRAHctwqtHAVJfg0VwavOTeIBOh2HwDHHGdrlk+gAaOhGfXRZTHgYraiF1br05
# DATA tjAsWPpffkzV5hO990RXNHGpkiXOjBtM4+KjyQoWcPdqudnWWWl4TwsOuHtiHCTQWQhXZyFoNOClDIOXwwl4Y0bBNdgEO5kEF7YI
# DATA btYgkCpazA5jBjwzreo6kIBWqtXy14YoargYuy/uL72jJOwvQgX9S7PVB8gY5tfYGDWYX5RYyqZPLM0fs+sJa20si5jOoh5GfmOK
# DATA 7QQHNOM6K3NTglPZR0cZOAC+jCtgeTooo3JyP0t1qOJBxRbHZ0OxHOCjYwKeioNiqyH5s4QupbyWqkpbmW+ySMiR5RtN9lW8DyIA
# DATA 5OSCbNq7t4AZkkwXR0NvMaFimssZdn5x6jCCDiPoMILXiBHceRjaaZJ0UYP6RucIl5kiXOUMwVEFHVXQUQUdVdBRBR1V0FEFHVXQ
# DATA UQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVdBRBR1V0FEFHVXQUQUdVfCZoQpGrag/8C9JFfTbQVQPnyOqYHEFeiem
# DATA YB6e16lb8LxW1cDzWvl87feien+whr7XDGz6Xj2j7zU7G/M2K5ixX217gd/yfL/utVtep1H2G4Hn130qL7oatLx2u4DlazU77W57
# DATA HZYvF2Xeh7kaX3qhhTz0Wya+jTxgsho1e601zwdBkD1fq2bIxPZuz9fklSq/GkGWX7s9X29Y8a9Z+b3j+xttC/lYr7Uu+n6/aZe3
# DATA n8W/tmP87foiZcuP13d7vNmyk2/DHnfMfnlEJb/Zuej787lX3eH1F4FESiPRkEjpyyxIZK8V9lt+HhJpHjGQyKBa6zY6OUhk0K23
# DATA mo0MEtmr9qv9gYFE1nvNdrueQSIHfr/ZHlw7JHKC/ryc3l9m6xxyhPI4uoJ1h8BydWibi+0H81ptEeZMH3kZzWYwrV+zh0VluB1M
# DATA BdpFefveCsW+U1s5uxErcxHVix6KiyglqO9RWfJw11yrNC2qoWdni7rN07ta8nmjZ63YJ59ztBaAjlt2KKj9CJKOcko/jKMDiF5u
# DATA pjSafCgVkrvF9CsWcmlrebEzxRSZ2IMr1UTMp2CXnOIQHAXSUSAdBdJRIB0F0lEgHQXSUSAdBdJRIB0F0lEgXzIK5CrEcRwe3Yap
# DATA R706zphRkm/JV32SBZmgkIvv24oCaFWv0tNUF97Bhsg9f//VT1/593+oMPHw7lqdAX5mT8IPZ3LYAG+kYPZNOAHC+T9fSjhvosXz
# DATA 8aVxOFkMQtbpl1Ndch6RmvNMjr7hUFUoyIXoAd3Ihz/JHEhpaMsREnNndNzpe3f6/pzT92uOcLmz+O4s/pOcxd+ox3mtZ/RFEXHK
# DATA B5Gz494yrLxu9DmfvnzMTWh1ymgHGVUThQEfkFVW5954vK8oibqFTtgBkgn66SBMt2YuGEXLViOvJDmOJ7LuVVWqk7wKpPQmsd+G
# DATA f93MUzSDsl1VLhpvKxATdfuaiX3QWBf5wIp6OxfxaqWxOepmvLejri+qerTXj46SiKbq56TACsukwL5mUtBcm/01O/f9YEvmb1To
# DATA 1K0ENVo6iOdVndMacZmHSHcm0pr1Efec2Yd503x9k6FXxTiy3l1mjdy+gUX2RT5fijtK59KVyJOCZzRVIguDb+4uBeWY65e07gDr
# DATA V+jQqB8hI1AZiJjvzcRs6MeY+/Fj0BBmSY2TcCkDjxQnj/2pFtY4WoQ04syjiKXBlbDF59TBkfmFo/VKFGRNjHYQ8HzxDqwXRkVn
# DATA WTvL+hzLumA0OavaWdU5q3ozW+lZUr7Kt4LQ5JcRv/oR+HtG7Qir2JnWEevJwCVeMvpNgi6OxnE6Ywka72NDV2HjnXVzInjmTiIm
# DATA s5Y8vWcDo1I0wzJ+Qo+g/hQt6jzBcUXsytxHQ/87sZI+Gk6T+GdTI3mjFPxDLw0H4OtECRlFLMFkSiWdTTOFdJYoYtEoNYuIwnTJ
# DATA I+9wOo4gysOzCbL7SsLJECke3EujNQ2sMUwI7qxSyi2sIig1cGxV2DBlyNk2/UjH/T0I8+Q7QGydUKo94EFmHaKxiRaTkA0bqlcV
# DATA 7414MkUdomc0ZlcbApPowZwNSV5SQQapfnSawm2lelhlAkkVGPPLLFDoOmNibdr+0gYjjKZHOoUf4USzlJtUq9ycLcaCLNQ/4kys
# DATA yHAXRMJrtFRq+dzjp/elpmXjht4UKfKvKeu/DiDVzonQiqQMPWVcmMdnwYDbRvbO022J+lDkvKRVREslmYWRejbmLkzSKKpgIj/b
# DATA zcqDHYCZcRrOjWBYNh5RXlCFpTTKhFPpKVGWYZfrCPtLuCrjCE1iV+hlCt84x+YBBTAn4zDugwZb8d6acpPE8GeUySACpwzGATq/
# DATA xIrNCgGJLatzdV9NXLqhKuyFpaBv1lMMk9RckUFiKRe0yL6anOWf5x/zUy+9OJWbVlV5CqT6s6wvY2KB1NwMaq9k9p/ofb4hT4zC
# DATA pUKH502VlHrCq31nwEMo43r68Vj6n6t9A7Yp3vlAjx1I0yya9OLR1b6F93C/rVuQXkKze9CrfV9DABaDyOwZoobHtuSEWlv+XbcW
# DATA o2tj0L548ytHonVTq90lg91E6oWfSF0UPftsSQibPb3XwTAtZvaVE0zXKB2fzy8d5QgKogHMbsi8rvAWvO6zpaP8PEqI7ohb8HIb
# DATA y7URnsmtSr6YyUZlZXKcTXtL3hEUmrM5DWZhXogJMLZamXloj6bAtn6sqLZi0pTOC7PSzJtQ8CRo+1sEdHO1lqyX4+h8IWnUyXE4
# DATA 0yCHncpgTYl+mETsUc+pYadRmmpW4UtkumWEq254P0pyeKt/Ov0K1KmzL06/UQyq3zPm6suz/8a4qn/zzv4GmKnT367Crf4RtCoG
# DATA UoFj9cXZ33mnvzv79emfTr86+xUF+rjknf4r3fJH+v4LfPdOvzWhgZq1GXj1C3Ct6L+OafU8kGypDuN5OBuogrEEdsi4ZxkiyNqK
# DATA eSTowzUBuXLVOWFOJi6NCTstuF8aKDBPXy5N0cfJ/lph5FHPkbKnayvC6g1soEU7idBZOICVbYBKJ3DT9KpiiVwfuwqS0P3Ce9ci
# DATA q7iKmRvf4gp3PbAqGvVmatMvaik2CU/74ZL3EVL9uB85YNV55XblnKo30Ay4BGZRgrOirFiP43gDBmzL6UuPbHdomahVEGsLnl7v
# DATA h1j+URL14wjeaDAKqE+NEni7suUU1S/GEzKHFpLD3niRSn8mZthSqN69eBatUKx2qamb7ZlC03ta9KpdEuG4Vc4KuLQVoDFVlxj8
# DATA XwrP0w0N/Fc+7u807O866t/UoC+VMZ96M8g/rcZyHfSpfBK9YTSawTohwwMIZhO5LMHJcDkfjrEiK0k/kKEWQu844TLnD0BLI1tk
# DATA dZQ6TNCM3iUDPzymcTLV2ZGItBlvPcCabLJgLUWK/zg2XKDt7Cm1OwIepghL1BGf6ZKBmGO/YTAXF4dlEDCeiMeCVEyIMtp/P2de
# DATA 8D5AvYlCoYD4JSygANQU/YM9FbDz9Br5Yj6FPFSPSV0OMOUAUw4wdX2AqfPGkZ3mMrubujdotV/GaL8am92RpBxJypGkHEnKkaQc
# DATA ScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnKkaQcScqRpBxJypGkHEnqmSFJNWv1ZtC6JElqMBg0+r3n
# DATA iCSVX3neiSNlZ0rQ9Gqt9ufletlvtz2/US8H1YD++p5P/9Q7Hn3N51AvandrjVUeVKflBaA+1Ty/2h6X/YD+qauvBRAUZXK1110H
# DATA gvI7EjClP6aBW6OPahZ6qdZoWkWvOEgCJcqDq6J6GDWilYjWW74XtCnZDc+vBeNau+zXG+rbSjyjbnewNp611fpVbXj1RmPYrPrv
# DATA +/XAq7f9YUPrxVkMrEY9iNYFuVpjm3WKac3/cac+rnpBo0z/+O1xQK+hYmnjczlo05fVHwovbbebtaC35aUXQR1JC9GoI2lsFuqo
# DATA W235QT+POhrw/2zUEX0NB9Uc6mjg9wddP0MdtbqUVaFBHfXDXqPTyFBH7Xqj6jeuHXXEO0zKbHrYLCEV2fzs08dI6Ml/qZnbkwGb
# DATA aSQzg22QHx65sjfvQB/KOeGaxgknS2+rgCIr7FWHPI+wsm2OHoru7won0pZGUAzAu8B4veWx7YP3RgiRVYK2L9ATE3pzegqF20Kp
# DATA tlTR5vNnc3IcSciRhBxJyJGEHEnIkYQcSciRhBxJyJGEHEnIkYReepLQQHGE+OgVJbh0cnvwPbk0XPZl9RCwHzJuSqn5KQ3ZouSr
# DATA S3N1GVGPrC5r+tA7CJcJQoNXKYeOmA/0CcVQLp7kQUTq93sUPP+crv353QlEkWAs0Pv4vuXa+z6ezsORnO/ju94P58MK+w32Bq+e
# DATA vJq+ulQ325yh7CSLOyrtjkrnj0pb55rcgWl3YHqzlN8zcJAaZ1IHWTUPl16I33Py5nNWPpH6jBIwEuGoNyX8DNm80Wh6sv2s7zh+
# DATA wMePZ8l0OtDnj6Ezbhoqjb/YirJIovQJtM1pREyWSMqcsgTp08ct73rpYoZONeqrFh2nhnxElo0CGyU04KF2Qk5vFM+xiDOlyUPK
# DATA StgCMukli3H3ENow8YTPY6fmUPUAzt5jPr/7CVy4OQWThDXdRUE77U2n/ERvMYPMtpxr3qag/SZsiGQp++g8HqKypA0gsg4VQATJ
# DATA pTqJon6quzNJbzpPxFymchxOR30+64qYU2JpDsxy4CiVAX47oiiPliwUbrLNlJ0o67BMOk6la1V0TgMmcqPpHEmnS93pycgLR+mU
# DATA DwZvlQh/h6o3Nx05tk1vjRKr8FiwucvWJmeXvjlO9Sn6E9RFdM8s7jPC+V704xWPFdWznryHDSkR5NHjEZ/Mxdn4tOK9yWrNXHc9
# DATA DahBdaDII1SkNuxjIxCHZY4hKlX/cH6eqDvnHMf5hAYSoyuI7ag4/+7hKA1eRk0nHPPraKDj0lGS8L3FXAoX22pm6jSw6MSb8964
# DATA MooVhQvV4meQqWc4TmoUze9LeOJf4RDJNBzZWRKb89xhMr6crvkbIkSNrKPGf2FhczTCq1Y2/wiZj8IbwDktvdM1CJpnbEsRPEJR
# DATA sCHqZXoE16BpbpQZ2aiZqLaHbhZj3jVInN/lbt/YSkpN4uaUwF+cg9xZIG5G4WYU+RlFsUq5aYWbVuw8fdg4/bi+acU9ZEWGw5Ho
# DATA 6CnFM68NeBOIUnGk0WX2fHl7R+dhMfUDpsMyFzI6R/UyQNLqZqxn5tqjW36gv3h73z0vsvaDJsK5ixnFs70uzvWGFeXOrgRV9jcy
# DATA oWQ03yGW6vYM8aq+50yqlajZmVnLE1K3RE2cnvRzziu5QyT1gyaW5kJm11Za50U02BbRjSBUmb9itLJa2vNLQ5WmFqd5sSOjWfoO
# DATA 9S3UOrwjMxcvec32dz1Tb70xmdSpV6ure07gn6ZZPk2ko6MEHSU/pZFZmH4LN4tv5O6IvyodNpmZGshpzGq1cc90dXhj9EDWTPSU
# DATA ActgmNQjrIKUGctzWX2ZFrBNhVUmT8sqBCb92bREYqdOH0RaBW0HyumLY3s7+o6zvbd7852h/UIa2hel7DxlIVTeAZxtkF01QG0I
# DATA DYsOhtqDbfRCJQmbKTRPVT71uZAV5P9eMdOoIPR61USjFanctTyjHcRrrX3UmYQtvkUQrpyGg5Ih6LCVtUiHysAq1FPsFJeSVbvF
# DATA XxvW7ryTxFi3wS5F9iLSJTDq4wewYdj7L+e5mHYY580dmkBiFhitW3ZRqpoiZCr6pOogA2/hUiZP3oChaanlUTVWi4muHe97WLNC
# DATA zMm+K8RcZHfNogrFjtcvTJsQjVG9LKMYpDhOhu3Z1moRy6fy0hPOIm6JMJr9jrHlY22TKdN/Ob73sBKkFuj09DnKi6OG+YU9XjIZ
# DATA mVU/iqOCT2IFAotgmyNKL1uXry+NdqdFDiLDrQcOj8UO+vvTr07/cPrt2c9PHwP6c/r7s18z1Af0oJ8zw+cL+g10od+swoNWHj79
# DATA 5uzXwA39/PRPZ1+cfnn6O/rxV8wg+rrk0aevTr8u0xOPEbTH93xL99A7BC20ESZEoeMtX9Ib6EYHFHr2LeofQb+M14m5N1G0sGVJ
# DATA FgRxSTpatTs1iY7AX9ZyzrLwr+qrGdwTFm3OUaapN97KEHpzGIqqgSUZ7jhClnWtuoSbJgmtK5frownxhoDhdGZu/ERdWM8UGsRZ
# DATA N/1OPDee4CumCQnUmO0F8RVZRJ+XnSO0S4ldOU3orifgdYDAy/NFNzIlLx78GHtox57sBK9470+pBkwMCJEK8Rh675D0wBoBa3jA
# DATA LAvVZpcQn0ey6SOB+3DMPEZx1rHxJbBGiMQW4UHbq+RmI2ZNO3ta6KDtSXDQIDfSX2Sk15ygSw7wL4fr7KYG92sZ23ca2i82sl//
# DATA wC7VcjUHso2uN9dargMUlKUMIloUQLoa5zk8btisqTf/6fguTNr5kBPjRHQBggAT8+/MN8ESGNNW1JZQfss4nFDqUpNuSa0JXjBD
# DATA 4xl1YZP5Ttgg2FdzHORHPlBIg4R6u2zQj2W5Xy9sIRgWk2OIkSEAJZFklUEiLwWoXLJG+ikwP9OBoIvxIqqI3r05kh2zxyMeeNSq
# DATA 7gsN5YQ6CuwZRBvkDQYJ8k47RB09yNGDHD3oGulBu40pO0LNz7d5b9h4v4zt/qSmu2MHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBj
# DATA Bzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dpBjBzl2kGMHOXaQYwc5dtAzww6KqoPqILgkO8hv13qN6nPEDlpdd96JH3Rkksy7
# DATA CPOsmX4j6g+qm1gzd17rxQnsfwH7BJIQBfZpsUgDyxv4viIM5W5vVuvn3G5xfihsj+7x6Ley36G/Vfq30/gBXR/5nSpda3qBX6dr
# DATA zXKrUw7qwbDeeT8AsKjVHrbqY7/WKNcbw+a6mNSDTRFXAKNbR7kKVA98RIbeMC77XvVYED1bsjEadDvN9Yik6kr1pDg3guqwWa++
# DATA j1TXO43jenVcr9bL9Sp9KiKIOmGr21wXdHBxGpDUeU0DkuZj0YAoGb1WLU8D8lu1dr1j04CCar3d6OdoQEG7UWuGGQ2oO+jX+31D
# DATA A2rUWt12lNGABoPeoN27bhqQMkrWOz50Wgu2lhqJsHGtvN0K8ehmDDvZvUXwj5korZsUaTca5rqleqXO/J+A+T+r61HNfKS0cWN1
# DATA 02K7cEIox8OkfISpMXgW1X50VLLW3u3PXtCZPSh9p1ZttJpddvvtlzaH1LlgUDrK6SzqXZRKpG1eeA9XTCprRW7z4rhaChefcDml
# DATA H8bRQT9M7m9mD2U5XLKjvtnmKJi9UofYdnIkIUcSciQhRxJyJCFHEnIkIUcSciQhRxJyJCFHEnppSUKK9POxdawrO8+dP8dVxPAI
# DATA N0hOeVMeaboQdgSgGYHO0xtXGObz5nTMAugrh7z5eBuWkkStKsRBlelEHV/TgrT5g2LSRmUip09auDPO7oxz7qiNO+rsjjpf8qjz
# DATA RvHB6zkC/U7MWhd8lpZdkMXTs/oo9LMmt3ETetxqcEHVofqqJMORyr3e+DyJZvOs6bCyK0akub1Wm7thizT7fjUv09zYInXNgx8k
# DATA XVTvxRdeE1vWqCjLPZnAtX7otSl3praEdJOXez6ivk/hhbievHZrqkQC1zzR5OyiscW75c2T6D5rRZ77WINfZJsBYxg0LJ+cf/aW
# DATA pGYHoeq3df1ElfVQZZ9fler3ozBdQDQaB2t7YZIJVN+biyQf9STT6VxukGPNkPUJjyD2DH/UCY1ZFe9HPLiNomOqNOgA0amOVdjc
# DATA jBWcZpoY4aFkSuZkxfuIFwDENJIHWG9RCfvRcLJEQVNBxPOcfDVgWrlj+3KO1EsWOOONI9chDthDw9GM59APJIuN6iwXfkqzs0U6
# DATA i0T/kBWzw8ligIE4wVxKAgQXqR8PBriy6LKeeoxxmgJj7M46W0+JEFAS5jsLXL8o53ydvLUzXy3z1dmrL4W9elFt66cs2cPr2tkC
# DATA 7HZt67s0GrHRyAYk27FpJkXBHIV0i8b1TYv9PBd6F9cha71ar69c2nqtptNl5a2zRX9tjolFoWyfCGRRrnOZqDWbP0syaQSoyUtB
# DATA 9LqK94boBtEsScRqonACE+UTiAiJ3EuKwY0xo0Jw5OoGM4qsrlgLP5MNNyWbh4y6+/QGTQy5WMX5oRZiMapOxh3+cime5HLGGUPO
# DATA GCr0qc6b57x5+b5zoxX1lAUNmQcMcPF0NBKd/SKwW7WTMM0k/CreO8LpZitpnTxfTstvlkx7UR80bpGimyafLyLx5TwJn/tubKDO
# DATA hsY7pxFUMwHH8VxQ0zKSeqzlwjFYcCM/ChdHNGp+RMOwpgWWOAAxS2S5R+Ed0GGEgwGcYuwqyVyeZpx+d4Lxfi782oWiRUTjbtSH
# DATA CFo/6iY0IgsVmYdQFgHEDqWtKGsZ/TN5RsEBh1QV4AdlTUFlGqTauoByHPw1iThLlfg02QD9UdQNk4r3HuwnRJMqKWVuqEBg/RAd
# DATA DJAI3ZEIrw1ZGG+dkCF/TC3VQnHJpqBef04FHw+g8zaOsPYX97bCyIesas2VZzKHB4e9yCbJnwDKMR0MvCMasnQSZZ+kN1pQpvZC
# DATA KDZyPQZePTwJl+KY0vFUZZhqtw5nH48DFIyKOeVLKgrc8C+xCvehkjWEFGbCJwtUxTXVOQfWmKP+MG/E61IEoo1eZ5VqHmlkbIFM
# DATA OPPBM6FqCE6ZlkVmzJQSH4NMwvJP8Yh+Lmk/FCcgg+30wiRZsnLjXcqzkP12KiAhzAs8TnN8jkOW5Msy6YMo5lSJn1ipX8IldzSd
# DATA 9i13u7x1Sg2NRsOBtLV8EV4O9o22vGTVR+pjXr8w7Btxu2rYt9jlsTRwpV8YTwCOj/rXAP1+A8x7JReqto5cA+P7k4IK6bW8ieHe
# DATA 76FpSB9D45psy0mFmHO1b+NTQJ8YSiJWiGZhnHj34S0OV1N3nUTxF2OqY8FlpmHSP4Jv3cbL/E+FkfmWoS6gw3zlnT4+/eezL85+
# DATA vcqT+Se67/envxXkC9/F5BdQYb49/SN9/JJZMo9LnuHLPD79w+mXwNU8xk9l/dRjj75+qYOi2+iFvzj7pYLLUDzO/sZjxsxvwaYB
# DATA hcZBZZ4DTONEM7tWfHGzaAoEtBq55yIw/aaer4nf44i3bWOQU9Aw1u5leeGM3GUGPoqeHgoXk/5WysxdviV7s2PM5GZzpme4acrM
# DATA arlcH2OGE2ju+j6ExCmvR4PifX1oPxugF/b7zpNweZVoGWoDKdnYiQiY00wD1hjPxFAQDi6zvaiunCpjOqF+TGY8n9gTU4fMVzwF
# DATA kfv4gcf1wvuItweI2/YI+yPXbSoX9iE02rXSN8psEs1Z0xx7P2gMT1cYMttq3mY7ZaUNPS1+zLboO3qMG9KfaEjXOJlLjeQvh0/2
# DATA 5kbxaxjEdxrDdxzCr3sEl7pYTHa2bfIptpjrQMoUE5qRZYzmRBZzys0oVIgZuN9YbgCergkVaSqrtUiG4WfIsAr0xHGcMC4GhaWx
# DATA MpTyMMVFHBk3RGGshsrAegGIzBLWFvt2JcQj2WaGaQJ97I7E43aURHweQLJdb3VTvnUa/SGFwN/P5ZEcYvznLEksmyGPGYkSB4tx
# DATA sBgHi7lGWMw5Y8ZuSPhzLdsbNc8vxal+IuPc8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEcH8bxYRwfxvFhHB/G8WEc
# DATA H8bxYRwfxvFhHB/G8WEcH8bxYRwf5pnhwzRb9W69ekk+zGAwCPqD54gPU1xz3okOY2dLrer5jdaw1qodB536D+h7Pke6rVar3l/N
# DATA zkbg+e0qZWjrOKg3f0Df889R3Wx3FZeFy1LKSgpuKRyWIKcrUe/ky7heL0SkG3VaxQCDoHbZAPvVTtBqrgTYDq42hrW6f7UxrEvV
# DATA uboY2oVCZXkFeWgVygUD3FDKVqFcSQztQrmSGNqFciUxtAulJoFfXUu5YIDnt5QriaFdKFcSQ7tQriSGuUJp1K+2pVwwwPNbypXE
# DATA MFcoVxHDXKFcRQwbgdWWO/lS9muFENWFROV+cfBvRrUCiqvZqYf1tbC0ddCxRqNmQcck/MQgwSwjRYe6wk8LGk8WQKPdsQJodC4e
# DATA QC4JneYTJmG3AC7CMxMbTfPMxNyzeGZhvVmvRXme2YD/Z/PM6GsnGuR4ZlG7H3b7Gc+s1W02G03DM+s3e37Yznhm7V49DK6dZ6a8
# DATA HmpDg5kJiTOebEl2UFjeC71IbeZnbV6pXLPonw+5yDH7fkRGbByWJCaFvShrgrMdkbzIkw9drfueHw0zfVm/S07fTpPjo2i3paLG
# DATA LovTVqjFVWfbZ6LrSN7tHMhEfmX10K9Zi8TqXj/Ie2F0deU9lsOwPz3hhRisuFU9XeesvO2ww4JnxWY2t2E/nZ7Eqtyubmag2Xl6
# DATA jkfDyq1CneTJcuBAaA6E5kBoDoTmQGgOhOZAaA6E5kBoDoTmQGgOhPZyg9AeqtodU8HdVigzfKZElzhJ6iKO7iEj5HZR3bxNHRvV
# DATA mT1Urfh29TB+jZ84jF99df8hLvJth/Fg7ySekHVFdthyNp++DiP+I0Axxj/mcPYf6hY0u82gNQaB7NWDTr3TbAWd5i2O0v73+I+K
# DATA Qvc2bMAf0ey9FkjH6+8f9qcP5R3FV+x19w8fsWzmXvcn1c/u3KZ37R+K5BsufJeDftU/fBSRsa604Ky4CP+NA9xT8dinu5X66GxB
# DATA o57q9h5J9FA5bquffzqNJ3vcW1EOgg+HxvCq+lEWaPf2wlKXiiN8tVsi6zGz5FVqR/HtjdbsKEbBjGK7Qt6W5kHlRm+StNHMEa9l
# DATA G19mBDhAjnY/w1aCSX9vFO8fSh7lf+dVaZq4q674jl/dz9+AIVjF503cW5HT01TZHmlknTn66ZRVnLLKqrKKOQzs1FWcusoF1VU2
# DATA imJfg+rKR5Dj0gogoynrfbBmlxFeebpCXjdBp2NTgK6KJ8ibDjgx52Dp1ENZj6S+59RkV4h0vgWka9o4On8LjI7NF1R9fMD8A0VR
# DATA gNGpezIYnX5ohRHXlKAeiIm0mSXHY9Lb8K6fd6cvasBkgZ53IyvsfnwSjagTPefeoKrunZAJXLh3d3QdV2+0ci7R55Za95ea0SDj
# DATA UUrWQ9Q3UntGXoeMLCOLI+Z7UWqHSXK7yfawiI2XThcJWL4DwalAf1usRmg4ZHw68VqQkThRMj6UxKWnDt0bsRh654pazLB2x9b/
# DATA oTTVqGBGulDYIrNz09qoq0pgtBNt7kVQDMnGEmd0OqNz1ejMrAtndTqrMz3XnnxqWn/3GDXEkWQXN5CjqP7G6DRAsnHcS6aWBN6C
# DATA LVSlfxdS65r0QLdY1b4zg2LWotRgqCElLCXXm47HUdKL9RjIlmsSYaUFGxd21v7jlM3u3BNvVXcJn1mEXSYYRg1ASdi/NJhiL8Ua
# DATA /S113m3VRFXuWdRE/qSMU2Vz6B8zA8hc4YPPQKdFHI6Knyw3iOCgjvxa29P4fMEJUp/zlqd1h+ko7adWDDs4TdEWwJqS++JtdqA2
# DATA zt9iA27TXb0piBvUXI755jezr5uf4UqEuz/Ehy3WpQzM2sITF6ptkmCQ2GLe5UoYez6kQaujnRnSgTolw+5gj7Ws7qi8tPOigAPi
# DATA 3TCmnYszmGtTsuDbg//44v9umlQUo61yVpliSqqSKkgyX4oxRvYdj0xg8mhLkgchmvaVYXf1eb7o3e33IY1HTwsLqIfGRrWfJ4rM
# DATA TwZ7BQ+y+SejIxNRNDEZtim9peK9EU4yKuCkL5NS+ekdEGHwklqVBllDCdLHTi6Vr4Xac4nsrW/O3lxdlFyGvSw2PCVkHo50Pt9l
# DATA ngwNErOS5JqeWHOuhdgEMI/HkQ1lm40WPHum+eVCLHomICmPvnc3HiOvBmStpUPAqtj0xiU/wNfZNGUTveK9DfgiXtOP094iRQFx
# DATA SLIoeRW5bNrbRfN3c96qlqtzFT0+db1zfNB5+hb29oRe7d//oQZWUp/yBIsHE/DMT4APorq1oLyjspApfur5VKAdOC1k/aUX0Ryk
# DATA 4n1IXTZNve9KxZbqCwIUc5L4vKIH98ah94Z9B84QiruEZ9Jqk1fF+wF9jbgiU/lfWUW+dBZv7yFy2fwJDbQ0yaAgEp3HxpwdUMMv
# DATA i55TxgKDdiDVL1SmmeShrPik0hfI3aik8NOECj2OCaE8+AG0S3EyMGXd0tAEEk40lKokL6PfsIQiceNMP4pF8hQ8suN4Si1EPRxK
# DATA z/NsdB7NC3Ue/2UR88qnHrx1IUgGU/2lMQ4Vmysg20DaMJLpELLdS0fxjPKTGwf3LQCd8fSmy/qm2iMIBVWM6qLEyl2TdxTNpeg4
# DATA C7GQmE7HES4cLSLuOPB0PJGJCvVL8yvpPq5/8HuTxyUwkWJTtU23KG6N+clUOmTJWvTGqSA0RSg5ihMa3U4Qiq7HLGMbG4Vfmq6j
# DATA 6Seq5ZMtyKrOeCd1TTitSL31sZrcUdh4YjzFQi7PHdBTMHZCuhfYrMXMzZsrsmxsmyvmimTWHWpgaoFXCwnL+C2momW+UnMbcsOT
# DATA Qqmcx3p6EVwu2WzLuVycy2UNQcF5WV58L8tGB8ozRVTIHRVYHSlHNmvBG8VzHHFmJRRGYoJiqUYTdsFkD/J5Es7Yp41geJa1ys/j
# DATA J1kHP2RVko++3HmNOtJie9NH33PH69pyls86ly8XwpF0h0WcxMqRdGm/vSlqh7xtOenpqCiVx8zvZovZc3msAXNYz/EXTo9aiRkG
# DATA d+6xTW6qCCDI4WRpVq1+MD0BDnmp6s7rHl9YwDtFVtXr3pt0f0SdKYwhGCGZJfw6JmHxmCvcJD2R2cMcG+08Xjpm/f1YEV01mwow
# DATA 2pBsM/BxoV1Ghld3+iBa4UXla8s7MQMz2QFJ2bHozSmRUuwvw5KTzbmcMo/bplz+I2Mp/wXIybPfeCBSnv7u9OvTL1cJl4U7/5QB
# DATA L3F/yTv7OV17TP/99vRr7+xXZ784/QpP4N7HuP0PgsCk2789/d3Zfwe80qMPX9Btf5RbHcfyOTDZvJT9/ok6gGj6eiSaJ+fcE1Q8
# DATA 2S3vpQuZsMqGfObWyoPcgDFm8GDCHoGJTKMGmLByg4OfDEsLQ948v4Vi+YbIgAkqwyEs8yacNPqbBlgWiuT66JWwA46t7l5VPKag
# DATA y0/FJ1QVNE98pKokquAEHrErBVrybolhmLK/Bugf5ShXFoyDWu5agleOt7wLu/RIbBXDji5xt9mHg00DgkyfJYb2W/FgEPewIR/b
# DATA lmXHTaQZ4PrWSURh0M+JuPtXiJY71cHNZkm+dT0truVOiXCASzfWP8FYr/GWFx/iXxIPzQ0N71c9uu80uF94bL+xoV2qZS4bMszl
# DATA U2s31wG5zKURU/IwnzBsK5UEINjxbC5D4SxB1wNO3TDsxrzwN091qdETR0dYYLlP1SCVeTzVY7XMjem2jMxmBB7FVCGx/CWEvxSK
# DATA f8muiEtko2ECYtpA8R9RV48zbFgDUWhHHXve9rqClVQ1qZwzFmRBiGPJEikIBXmIDMDKZ1qeRUmZrToqgcWYe9lDy0zAjYhymQy2
# DATA jWaDY2A6BqZjYF4LA3PnAWanmcwF7OGbM+0vY9lfkWHv4JgOjungmA6O6eCYDo7p4JgOjungmA6O6eCYDo7p4JgOjungmA6O6eCY
# DATA Do7p4JgOjungmA6O6eCYDo7p4JgOjungmA6O+czAMYNmLWLm1iXhmJ2o8xzBMXMrzzuRMS3Um9/IKIu1PFWsVcjwmvwuOZ5HltXb
# DATA zWprTYYDu9kMhvX6uFyve357KKgzCzxWpJFl4LHaCvStasW1gFRbiWu1uSmu3W6z3QhX4hoEFNd286ri2rHi2mpvjauC2a2Na73b
# DATA 5l/zca35VS+g+ns1ca21r6QOtHrtZuivxLVevco6UG9dSR3ot8J+c7W+1jtXWQcazSupA61mu9vqrsS10X7yOmAFR6HVm61hs1Y9
# DATA 9ps/aBfwuNSh9hqXg9hRX6ohdtItWxC7epO6jfYOELv+oJGH2NWjer+aQewarWaj1TAQu167F3V7GcSu1mm0W8G1Q+ywh6osqxt6
# DATA dK1b/DqLVtdmmzO7/2JcuqLTtZYttTbF6coh8zmV3XypzW2+VD0nzAJdXZVRvmY9zcBEQU25Oo0VOhx8alhwkv/U+HfDhYsnVKe8
# DATA tpDhpDLU83Q6VWvWUfYuR4yTFQO1iLu2CIxrr+gv2Aibs0pgi226WmMcX87x5RxfzvHlHF/O8eUcX87x5RxfzvHlHF/O8eUcX87w
# DATA 5Vi9UaHk2OdJif6efOXDe/T1lv5VQHNsbH76ytvq+F/fnITEYT0mmTGTrRfFoz0Onclqop+ZVj6l/03uznGbBKt+UAA29Y3hMDrc
# DATA Pk24PT7BsybwW8VQOBjr0ZRHBIM7czqI7qD95oP27oD9C3zA/qLqh8/MwfvMsbVdDZFF3vg064RGKLIsILA8pO/btBCf7jn95+zE
# DATA 6nnqO5mj8jq0EQsqBFcsjFjUcThHFfGuAvSwGALlKrWhlAMz0kIfLuCN4R0M3tECULBuxGyw0FL9hu4BTdYxTnvv0NUpRO61+qHI
# DATA RDGiQakrUL2dagFnOVHOVV2JNyD7+Uw5zqF3pULgadS56MFMphVKZbqoerhVSanQ5OC9tuEXrLp9b0oj3VCdVpfNr1p8+4MQcotG
# DATA pj+JTsIEB+qVoOhJOJKj+aGqoN4ICWFOAjvQ4zARYQqJfP489DxkkdQfLuZIkjkEXdQoX42jzmVDbZhISTDFhjsIbMLw8KUfhUZK
# DATA PUxZpUEJa4WMp+HT6vF8S/TeBfXmApFDL2IiZglp6IoEAcyUCj9MFMBgOkoVj9HQdDiY5L53gl6I44vT9lsi+aG8Zk0mvkQn1u1Q
# DATA nI3sbOSijVyoVU6WyslSXcY63miNX5tc1fdjbgNsJIRK6Ekr2FCO3be0q25YE/Em4MDi3GEIDqzHJELOQaVyOx5YP2Z6J3MhI9zW
# DATA q+chgmtVMWR3oASL1wnIXuNg4kvsEsLLz4mwft5E2FzIItxYH2GJo4qyX4xydXOc2TVmV11UrT1+8S3xTO2fm815CrP+nsU5WBvn
# DATA xmWjrB1mdMP7631u58Q4C8BE2rpk5fXaaFuxVtVHR7qRi/NGIPIbi3jUt0Y09BbPLxf5fRmGZXQPZ3z0hhew9VzKgJO59+JTIkod
# DATA SpI/pIci8LjueoPohF3a7DieG48qdLDWCMkfJSxUZ8b/SXSsmVdGAuxHql/XXSGAayGw6Ng/ywZ5xfuvZCn0ed5DPaPVzZLZ38fO
# DATA IFFd04xMcWVLR8qNhVIkb2bTA1M6mmYIBy6eb5qyvcBGuD26OiPcGeErjuoVa8vZ4c4O32ZWPzuysWqw082AfWBoC7YKPHA7NFaZ
# DATA VnicDXVKorSUqZjyUGMETqHXib1VGHUQ+EwkOzG8Kici2txAgCjpIhbMjBwG2aS5eml6cvZSbtiQwO+iUuhZBI3OfcdP3oWfPGEf
# DATA Kp4Qb+rmO8WdLFMIfNpCTtZuRcv5B4rts09QznLjghjJjzcjJHW+CkTybs5zD5c2VRlAaZMIxVQApibREeWY8c+yH1aQWPSfAebO
# DATA Sn2WamTKN9Jtk3lME2ZZgeC5csV7M0ySJURZp5O8ezwJmdnIVus8WSovMYuyYg9kIhGDz3w60X5yNXmwG2m2+qObSLa6ZPZAyii/
# DATA Jfkmf7WKIl3gzb7cMEMwTs1M5IlYoVlVvmAxv725mHWjUMVsnP7ZkozsteAeQxf0e+hiYeSEwmRNyGLXqxyphawXLQBRiualFwk8
# DATA HU1PRkuRhE5Y2RidK8Yis9RDZc4b+NBBDk2v+ERFuD1pN1aIuV7mguX40RaYcdZf6RYr6BElkZxEYLHSkDPpKzFwLklNAsvaaT8O
# DATA aRY4ZgN1EM2XNJ4ukMexcl6FuiUr3JiZzPOiC42uGR8tNUs4NPg+wIyUfW7sAcMCYSzAtSdum9sSemPleuk++N7OfTBV2DndInTd
# DATA yJswezu9v1zpfzXbRooVVo0ITbORMYzGcTpj7WvvPe4xQ/YSjMLkCLLSUGacpJpTfzJNpH+VtiKd6yAEIhlugStpl+tT9ex3qz/Y
# DATA uVtVYxfZV5DXR1JDNVD1Q02wNk1S1r3RXU61sSh2KLwtfDoO4jgoSsW3jo8mcPXIRFRbmHCssDQ4jM5klrBePfW6Uswcj6toezsk
# DATA 7LnoWt+6UNeqZd1hmPST8AQNhHcnjOKBtVCtnGv6DmU9RCG2hVLmQPZe7B3bnsGMhgtLmzy9xbziscvPrGWr7QG9JJwhz/lIqN5P
# DATA oT1kT1auW1N4qRK9WYD3E3loX3yfYobA7EU02se9NI/A/Orsi9MvT/94+vjsV/T55+BZAlv5R/rzc3Asz77QF9dhMb89/QP9/6vT
# DATA r8/+lnGXZ3/NUMw/ChKTg/4dXfkV8zO/ZnKmd/bLs78BQPPsl0zHpLBP/3D2dxTEL+nvb+idFAJu+jn98Hv6me75Z3rJ49Nvzn7t
# DATA MJnPhaMU29LQXaluUdU8Djo9EF8UD2Fdmh6U+PsRNrvDi9oDsk6BWo5D9lyFZopgfK6hBy9cb1jx3n4wG8F8oc4UhYVYK4MmUwfe
# DATA ys98c0Tjl7RExM8RNG0fqu4zbpqguVIo18fQ5Epp7sLWQl5TVx7AFeImVe14am6/x189iHYtRhAJu0qAZpxKVOA9lJ2NEc78huAH
# DATA LaO5o2fuUnbXQM7kVVJeLY/HmOoiNFMBVPc0j/iIWg/1mI/1e+9HYbpQy7eUYwtAoZiugJKjvtL4nlPmDHnzeBQpl3XC/nIykPqL
# DATA 0SpOc7cqudnSKba1p0XU3C0dDqnp7ILrsAs0a/My5sBLsZx6Y6bA1VsCOxkCF7IDbs4MkHpZyAUbt/mstanr4HAWks+Jhpua2YUm
# DATA MkX4plYozjLnGE6MkeJx2gdpOLd46dko/2UAPv02ZIb4cjS+Mr0fzXvwe++K48xGfMtioMil2fA/Fjuhj315UI2CQg3F15MQ+WRN
# DATA zh7ghW+K27RfVn58tPM05X1kHu/hEltEOxVpVEJyxR+laJ28UYLdVqFZRnPoTYfedOjNa0Fv7jTW7DQFuojRfJNTgMvMAK5qAuDQ
# DATA mw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr3p0JsOvenQmw696dCbDr35zKA3a416
# DATA vxlcFr3ZHLQG7ecIvVlYfN4JvkmhxzQsej2RGetwXvaWQjfsZBkb1EWHin8Jmnl+Yac/iNqruQwmYFAb+kHj83Lba/he4Ht+tcN/
# DATA ao1yu+6RfVzu1MqNcqtT9oOmF3TKrcDzW/Slli+MZrvd6ETyjnycg3qQxZnel8W5GWRRFrKoVTEatWa0irJsdTy/0Rq226OyX6Xo
# DATA tT7vUGSbtXJAPzTbZd9vl1vlRqPs1zuF2uJHvcgvMA+7zXAQBuuYh/V1SalL7Hsqxi0Lwli3kpKv4/12r9ddQ2T0214taH/ebpbr
# DATA lJJax6tSmtqeH1Q/L1NZ1OqUQt8roBXDqFVvro1bo93K4kYBW9ncsWpGNU+L9Ou9evMSpEZueprUKK3YIjVSXHqdXUiNuSsgNQZR
# DATA O+pbpMaw2W/1M1Jjqx/0Q4vU6Dd67dq1kxqxt728zaShAdfycYltbB7SlowNJUQqB35hRlxvf9fDv2RqeGxuZEHo8dZaYpRf2Zzc
# DATA 0esfWPFbO5fgECEobPv8q7ib5yDaND20DPCcK1SV+8XAiuL+yqCQhTxpUJ7QvzX5N7daVW8YbGSr8d21hEcxFinNMufLlkutBaz1
# DATA CMeNqMZzK4O2J9fXAsmUwC6+ncMpFA3PYguTIceBdBxIx4F0HEjHgXQcSMeBdBxIx4F0HEjHgXQcSMeBHIRo3Lf9svAUZdMx4I9k
# DATA zWjk4z193v0kUv5Mxj3uKVwkLuAJCQpV9R1s9NvzGcnYGwv7MReImqtaociV84MREVmIJ6vj9HLU3pvFUS/SpxFxRg7+wy7KI8+B
# DATA zE7euNPh7nT4zqfDi0e03EFxd1B8u+72M3OA/F78QJpQicanyRJL/rEcsrTBN+bIoyWaiiYzkkOdePb+6qlnHAXlnlednR4gFDmZ
# DATA mYaj6ILy2UbVUlyP3MTp5ukYrlH7nLdTzt5FOZt3lHBVxIfN96G/xG0/pr9bNLNpUJwL/vBD+fg86GWbPLigSOQbm0UiVW6KQOQb
# DATA OMU5wLFuDEqZHiQ2y3hkuVNVwXlwnM4Hl5WmPEsIeI7igZxgns6ZApHy0AQXFILxBhHVoxEMIpqwTOXgMadEE1GeRDvzslny5o5Z
# DATA 8rbWBKUxWWfIG+EIugKs1cvRpcbEF8yZa1nCYVlRbwDvMj2NnOIFEp7XgTlHQzP+UBMk6y+Wk/kIbHIVGaPbwQXz5ceb80ValKop
# DATA iz5bJlkdmYQJzUm9Cc1pPfQzDAaFdCsWJCAzkMF/YNFwlYomQiiDIEHKHBH6PEN/f7zUxs1TrCP/ecc68uF0wRoWP10cZfmh1aZn
# DATA Wn16Oh5g0wgwDdQJzDC9QoNgmpHCGPXJ1KDBrEcZNxpOFzjxVvE+xoSAtRVYKUHsuqNR+DMj1PGE6rNZV3jB/Plwi/as7lQlh2h+
# DATA 7c30JcmhD5PpMeoApZlmN0eRQcfyJjmqNOGiBxWOuxNvMUFydQ8DgWAGogLLNILyPqSieXH5Kbabj3ZsN1yplXKLhaxlRYbxdAH1
# DATA 8QWUKkZiPCR8Rhb+flCx+n3ds0BpOZaulM0yW4g3lOpC/XUxP25WyvZlUWjIzGw3CXeT8J0n4W7G/YLPuDdOpp9pyTbex2J2tAiV
# DATA lXe13HmNGnSxhPX+SyTXbKtry1ZKa3OoXAhH/K0of7ayL1IqTG+KnUPysuWkp2OiThrf+eHKtko9yV9Vl7Me4y+cmtz4PsqRvQCf
# DATA YNYLK471qXrSBF77F7KH+Og0DzfPqG7d8yTntKOwrWe2VEn1zRkOZgPVFkPtP/7h77UZwa8cBiJlJxakN49GI566KNCEKHp9H/Zn
# DATA 6h2JlRXOmRbRhwobzViGi3FXF1foJcPlfDhW1iwbrDw3OIrlZ7H8WIwM02aImlmaXx7veYRIl5JGLlFuJVEmOGfUAPUKtGCGMnTF
# DATA SZisaOrmC5ShRsZwZGLVSyirZQXjrDZnte1sta3UN7d24tZOLmGxbTQOr1N8lwFNA6Wjz2LuyGteiM9p8D59QfhthgDO+Xn2WsvK
# DATA 0onYimxb9nPXcmsastRPl9+h/pfPfvMVb683Pg90rx813Zm5YFYY5IBIERnv50H3NjK+WvE3r7+oDQV2ZOXSLrE1D5voZldMfDtX
# DATA GV218YJ+f1/r/86n81yV2PvuedE2gZhoZ1fOyeaqFe/a1mgr89UsmMmuVF7lkiof8RYP0xRSCxGFGnbnNTkTrOKstifbTrXskvQ/
# DATA saCqZjR2KyP2lgTxhPAnsa0YpZV1AbYq9Y9Ss78Ejc8Yt++LM9UoNTNy+GQYj6Ksn4ihVjvHXp2EJW/NSge15igTb2Z5YLXCCRNX
# DATA Nq7I1jcydQtVQO+08voK1Wd6A60djC7V6nsoVYsx3Y/twVk4rCfdCyfQDp5RAmKcUwyTGS/0sucYKHK4K0+GkRjwWceFlEFomvs1
# DATA Xtgio6PiKZgdUmiEptPFjLoepR+cF5e+xfn+sljPFoSL5+g8h7A5XP/ADK6vzn4hvCuQs749/WeF5gKcCyyuL1cJXP9Etz0GoEvQ
# DATA Wqf/aoVDnxiw9Qe6R0O2vjn79em/GUrX6Zd042N+1+/O/jsTunDSwTv97elXp/9KlSYcOeDWc2H/s3Fvbd0AKjCZAu86Rj/B9c3Y
# DATA MUxqTSFPTl0Sq/dRzzgR1e8T1g2XpQstu11S3NAjNPZh2EU/JbN1UcPmOgOx826EGcI22NYndJeJkENt5Uz/rGe4adpWoVSuj7Ul
# DATA tG/Df+It2dZbrTt/mlJx6xvzFewqEVuhgK00XEEtEEpiHF7rnOK6crTWhyEZnfiZYt2olqrVKo8alAHURVW8D2kAMVYPEyx40jUM
# DATA Z1gL1jv/52H3EJEUHHVqIBQorugBDQQ4W1BkaJ1b3TabKfnG87TgWecmwHGz3PB+1cO7ZmZdfFR/OZx5NziiX/WAvtN4vvNwfiOj
# DATA udTGXNJtH92z1Iaug5GVSzgjflLFbLeTSZPuMFWLZn0smnVhmYfYSVyihMZA+lCjiSkJoxgsqUlfv3YQxiP4K3shWEXMFsonC6Nt
# DATA aDJ6TAOcXmCOJ+kMSYKLlFrIrrSsLGTWDEjlfRR/pjTxVvQh1Tm4V+ginynn0+bs35hghY/nsAsmRM1CccBO+4zMErMgNWfFKUX3
# DATA lmS8PYCnLO6H6iR7JIZhlGIfYpwOsY4ZwqvRE+4K0hUPsAGxN4zGocc735nCNeOxyKG0HErLobSuEaV17hi001RnR/P55mYBl5kE
# DATA XMEcwKGzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOsuhsxw6y6GzHDrLobMcOuuZ
# DATA QWcF9Xq1cWl0Vn3QGrSeI3RWbtV5J3AWZyzHpcMZJ2imqp+To2j67XyG1zqdzTlerXXqqyCnTsBIKhWUBZdqVdudTncdXKomgfTi
# DATA hCWo1MuaFluqxvHkA3PtPE2q36m1muuebzR2er7T7TS7655v13d5vh11W6FfzIRxUK95QdAsU8VudLh6B+Oa3yj7ge/xtbJcK/t+
# DATA rezXW+VWy/Pbvh00bxgt4Lna/Xa/sy4HGRdWqPmtjlev+VTh8WqvOuxUC8GZvFsJrnMJBBY3IY3AktZoIbBqzWa3FVwGgVWNOlFo
# DATA IbACCqiVIbCCfrVfzxBYQbvpNzvXj8CimVCZft9p0h4ENFbm/Va5kUZGPB2ixwfkDPdJ23DK+NQJ1gEk2rWyLhBvMXpYcJlYY8DK
# DATA 3WHB7DemeFuZ4tkDetQuzgPXzfm0l7DNXkJZHYSfcM1iWzOfiPxCgMwRPXviowy57AkzDK5ZsStiuNZ6fHRFzXsYNkG7jPNYRQd+
# DATA Y2v6xd/Pyaf8i5pIDvsVc1tPNj9vxulzXrNhCrcZ62Uq+E44rm2Vd/O0vlCZ19XJxejcySVHwXG+HOfLcb4c58txvhzny3G+HOfL
# DATA cb4c58txvhzn6yXjfKEuqBPyUf/Qpn7NsWTKGYHU3Za6Pl0kvQgVhGvVYTxgI1M1zDuNKgye+RCwgreTZIo4vqUsLzQvMnmoj06O
# DATA pE82r71dMKatOQGbsCVMLkpC/8K2Ri6HfWGOmUDoO3UVn77Cdo2Y59472dF/sqOX6Zq+YP/wEdvoD7PYYKvlIJ5QdiiqGcuIKt2H
# DATA Yyv4N9H5UHOFS7WEc4zjUM5QcanjrV3sUab5Jb/Iip8S1KWuBiehPpga+9Q7wZlFZX3SbxxBqtac+zi1U9Y/0i+vb7M7uAypfLJ0
# DATA 3c5Stv8wFxkRozJx0CKN6k04DYh4iNV/+MgY85++YgKvIG70VnPhVeqrQGGja9Tas2OQt+RGnRt89qiYXpVcU9m2thdO57rC2y0Y
# DATA mszh9RQQ28uSZ3tiQ/fmyYimfH/1V/IVmwHp6/5f/IV8p0cpTz995W1GPLyy/3CD5a2MbuoK0/k9ttj3pFCdxL1TU7iUmoJTUXix
# DATA VRQuqm7/VNUVjANWUiRifZaS+zxEdbvzgZbh5pTyQdYFpC3jzQl5S5/dz5QHJJZ4aNuD97jd8jYvLAptfCqXHWIsWG0ve+oWYqp1
# DATA CPlo7EaBe0NiUlII1Kq3i9s/c2ITz8Hhav7vFZMT8qIYV81NKGqNrKUmXFQl65MkVqZbPGFWI9luMGaMSpbRAWHlshQW8AmEzMYL
# DATA 0XBYsp+6ZAT0pTKqysMVBaNkKor2lqYHNA5CtuingznDlZKI3ehM4FLALTb0PV4YZL3xSfSAfbxKWeNcjtGLcU7ehOCMO2fc7WTc
# DATA FZRynGaW08y6gFW30XS8Li2td0WwiSq2mssrJwJX84zsc9OKjTchcq88CzpzddJf0zsxtOK4vg2q6eIpw2V2luUE1ikjRyP2aDMA
# DATA AWvFPLr9BVxMh+jT5NOBuqAsavlWkj/sFle3/cQvBaXaZzQo6hhtkJRXTjV617v8iatsHkFsbjF9a/bQCgE4YGTDydTjrSRbwMN1
# DATA MbzBPSzcuQIK3igmb3xYWdV5fnXkMeUReSllI62TOFsYgbOZtJqSkjD7z+FxeE+6WKVmBsKKdoOimah8YL23k0leC01Us0JAWmyX
# DATA nNLHogETomeCSBotlSPUNHcoXIkAFz19gtNdPHSy5pTl/qt4prgwIpKNvOjNF4rCNIrHuMgbjSBYBZE4pl1AuyvVUSlUhGwqYpvJ
# DATA 2dRCSivvOsXcUq/wG9ehmvOZmnO+7PyLYaFmw4wzUZ2JupOJatsizkB1BupWw/Npi71+kGskEwx083icQZnuyTIpC6CWLAqgpM57
# DATA W8sgQmARx3c4u+h3NJX+lMdq6HKyWmh4RPHClrPJ0uhB7qjgytE1sRESFNUCCDqKQUCNldp9xPqW6DzWeOvUieM1lqrsUUAF40+K
# DATA DqQsGf1jZlyZKyw9AeR8xOGo2MmeG9MtbWYVmY0PDP2Rz3m70rrDdIn2UysmI3YOYHRExyj3xdssTLRI7UvefJelYysYR/N1S8hR
# DATA Gh9x2t/iT1ts1zwbXHYS2AaLoplvMhtzZYzd1dJYLwFg17lxQQD7w0ebCeySsUJgxyQu0ox05bRfahL7x9gySilPFqls9+IaOGHt
# DATA VCWkizkQyJx6BTrGJowQGyi87oIMXaWYGvcq3lsxC6wuWGjXG8cpzx5lrwu2KzFFlDeByDVurbwyLCQGIIjodYnisz0x2r5Qgy6Y
# DATA wf/xt3/YnMO52igZzZKuSSTCv/Crxr14bpD3/EtGX2LtWzKqRUt1OtOn7udU2xLW8cXh1Xks9vndAR8Kp7nBuBsfLcB9VK7fku7u
# DATA BBUl9MeQjH2W8I37/JtM2K8iRy9ZV8fpbnX1g3AsVQFS1lnWSW3BFAcKtrLPV1RtoVM9iuZAYsnuJvO0xxgP9F4M+lgCLSu0rgmU
# DATA AdEgyPqj6FDvSUWhNiiYBvL0q99/uVDlE9YZx55S8fkiWkQ6/97DDA6TNppAZ0rMJ2HMzhy+oI6bRwBAvyUNktckpOKkWUXlgJH1
# DATA Axwt4PykDJzAhcQBzeUpYHojUBRpqEShXUnVM137BTPy3S11Tw0SkofFFUpvnoTHNG6eUBp0Zn6kjhIMlUB2KNUyIRsm6qfKKKBe
# DATA bjJncBzCgl0i8xNqyBPTM6hedUy9RspzyRgSj9ayagaXm8dKzj2i+a9W4Ybt91Tz9eNd8/VjJvBZy1U435i1brUclkRH2A8uB0Qo
# DATA IakaMjDaZOr1RvI8ZV9FZhlGgwHnsN0PhN2UxatphsbuHblHVWf0pmL1xehsfyq7WQsZmjcSZM+ibSSYK5I9ZNfq3YV6YsfOFrXr
# DATA jzqi3nAK/awQ/lIqSV0QL8XCm43Ro5KIbILeP55+e/bXp1+d/tvpN2e/Affu7OdA4tF/vz397dmvBY33u9Mvz744fYy/p9+cPj77
# DATA zSpRzw6HWXk/Zxofnv327Fd46vRrusi8PUHv0d8/enTLV2d/S8/96ewXwOkhBt0kOikb9N7XZ7+kv7/Bz0zc+6ND6z0P3hqpaTZv
# DATA Xqac92O00olsCwax4UfGNyPK9zDHyGLoQ+mHLQVZ38Dv9/V2kiTqxTNlc6UL9Efc2sdTFuvfStJ7U+JlNSAH07O9NMidm+borZbJ
# DATA 9aH0pOpkK4kfSVUSyZPizeiJrDXH6ORaaNm8o3qmDl1QVsiEEW8bR5OF4+ntUGZXjtQTs577cu564GUWv1mXDAjdu4k9z93Yx1m3
# DATA RNV1eqKgPppwzjprgv7lQwcotHg8xhkdwISosA2M+EL1bwsGuNionhZi7/xEOMaeG+efcJzXSL1LDe8vyQLMjQzt1zCy7zSwX2Rc
# DATA v5lhXapkMQcstN7TbDrXQdIrJlUviohLNWS5ycKImNpDIuK/MiaWBIoli7OyxipKFsfRfDrjZ6KUD7RPyVyaD6f9dBdM3kfIQ1nG
# DATA KsaIshceAt64S8kfx9hgMiWrDHu2ZKDPqgu9M0wXCcBgIQuMUiazP7+k3fZJhPbDKVpyyYgOjpAA4VhhUp2uDGk4EtxXD85qzTNz
# DATA NDxHw3M0vGuk4e0yeuw0V9nV2L1Ru/0yZvtVWO2OiueoeI6K56h4jornqHiOiueoeI6K56h4jornqHiOiueoeI6K56h4jornqHiO
# DATA iueoeI6K56h4jornqHiOiueoeI6K56h4zwwVr9EMurXWZal4g0En6j9HVLziyvNOYLwc9a3WsahxtWrNUN/8VivPjRv02h2VNxTB
# DATA mEZWE0QtC6Jer2ZlEwhtTw5PBZ1ceK160Kv1VgoqaPheEATDoFU99uv1z8tNr+OX/VrD6wT0p1pu40u5E6wpuVU0XyOg0BrVYb35
# DATA eavltfxyneqBXz+HOmcCW8HEBa21GdC2yH0Ueaty1hpZBtRy7/1OvRc0a9WVKNeaVc9v+J+XKa11qi3llj9u1Cnun5eDjr5y6QT4
# DATA wSVAd9wqNOhOGpgFumvVa7V6fQfQXX/QzIPuwn6nV89Ad61mo9NsGNBdv9Wrdi3QXcuv+fXWDYDu0KTK2+0Nj4cX69YiH+77EfUC
# DATA cViSgAuLeSuouBovmGXLZfmgld2y4qTSObTiiCz4++2w1nngLzSoeux7q7LhpJ5RS2Brk27cqquRNGZ5HiGnwhZ03fqtAkWi3Spm
# DATA bW3OmIFPr35Vt9HgdqgF12WKOLSbQ7s5tJtDuzm0m0O7ObSbQ7s5tJtDuzm0m0O7vWRoNxvmJsnmA1u3BaTWxym3V/a/J994yZGx
# DATA XAp5Np2HI7kfLerV98P5sMIzyT2+uP8q5QCOo9J7lBNtBo2ZxYxv38u945Z8ox9T7kXm03ewHW/Pt0P5RA6TWYEU31kIhp9dOXKm
# DATA CWIyBTRHOtwhaneIet0h6sIxH3ec2h2nvuhx6i3Ct9d1zFpaAdvB0GuXVVZzzPopCnncBHWhr45nq5qBr97e0b6StNXNbsIOjEwA
# DATA Xj2V9U3qe8YsyLMYxjEL0DUUtoF9/7LohC0WvBZV8TcL38p4CilmM6yhGHCoWvL/nOjq5018zQUTYb+5LsJtK8LB7vHlQRWUNo4H
# DATA R5OunBNJ9VCm26u+5zgQKzH0rRi27Qjmo7eR9/CmalGREQ16fnEPb7KVx8MYA7wwOdEHkt8dQGUTfQgfw095oEPbS8ksmZXYp0mt
# DATA dASv/2jpQUkTlSwGL0+MIvHWC51Lah2fG6dmqELsUxAUIMycoQ6wN4XRo0LSx8GZP8E1OUrnWHfnKRVLMI3ZIrZEAHAanBUYeRm1
# DATA j5NknqzdHNpiADDZ0Pul03GkO6L3aPZyjBnSkAEY3L572B2sEoRoZ33N+YCGF+dgsYPEOkt2uyXr7NYX3G69KBT2qcsD8YK5tRC8
# DATA avSNcpKATP1JWXRb8Q+6fIwUpshWhupTVxV6ThQ4rgObuqKAdNXk1DVqUuvhqbspIRbqH7LapimwiPQbCdKqhnVWbc8UpHlPj54I
# DATA LVKBU2l+KttiEeZZ/WVO0iX0sFFiMVb2GSoYfUgjZSghMKlJeQNFoZPf4RuMUVKU4OY4f8RirxLliLJYx/hdM1GLeQ5IURU9o3mc
# DATA lFiZnWOjVdlzFppWvLfxAWyQIiiyAnAEY0u0P8TC3PZY3wN0RcWatylFfR3xt7XEVZ9mt4gNJYFzr8RTvpK3xGZZUXVCjzGfHkVQ
# DATA sap4llE9ZWXRscegAkV92RRd/cLVGL9EAjZ2n+QsTWdprrM0c+OU85g6j+l5BurTF6aUGKRKWTGZTsesUscNIpOnHI2kqawVSayo
# DATA el4SZ0VJBiPozqEZYX2aqWDsWfFk9U61K15GvBgF7B22EpS6o7RJtdzIYaLnmzF2Ey7gcIQNDCKQ7aBgu0DBxOKyTatNdxo/N9Nd
# DATA 9JfN92uVTs5V9Xnz3VrGM29+PPsYsSz/Lshx8Q/85maUiy4MQbn8cBJRZzJj12IZRxa1ZYj1Db/hHdkrGUG9SheUG/GTSBHIaAqC
# DATA rXKjZYnsduz97VK9GODrHOMlQsYekhRrHnKqI+UeAsbWSZgORUtVW+h0aTRKr4KDcyP59/HJlPOvT+PULJ97tWo+9+ptK/fu8UIN
# DATA ks19rcokKJYC6DxnOUqRxpS7xC88ioAvwmZdTx3CFaHSK8itXBu8eIY1NmeY1aAlz75PfSrF7p2Ep7IzmcBk+RYUal2t1bDybQ5T
# DATA ipfJ2HCKJ4s5hhyIlo7yEyseMRjWQzWPZleKgmcmYcfY0Th6BvKueYG8exNVIBFZiWx9MJd9hWpXC6qF7CvxVJpN1CMpipTmqaKU
# DATA CmKftEbsR+8n4Qm28uqlAdabzZYGniTP7D78gln2/ub8ykYDhfCb3g+1da0z6R3mVAg3Aug+oRcek81hzHSycO9TwxsptFOfVYfH
# DATA 0z6T/Lwh1oG9j0QomJlWuGKWT8yqTEoDPeU6a/KiRV9FttmD2YVrWrA547KBUTLOOAbyBprOw3u4qrwuE89vUw3r67wKvVqT9wxR
# DATA RcW2QHYh0HRJOWLEdmOMPNe1qXe0iBXfi7mxynvDZiNvOX9WEV4vikMiw3gN4jkkZm2O1/97+vjsF6ffnH4FxtZj7/T3p787fXz6
# DATA L6dfMXrrq1Vg1/+kn357+i0YW2f/Dbd4guQ6/dPpH+inr89+fvbrEsKhMCmsb+i3f/POfoWfynTHY/r9F/ymx6ff0Ju/OvuC8WBA
# DATA dikC2C/o679RgPSTY3Y9Dy6VDOqHLnNs84CkD0lj+ECpSWpcYLLozVn9XjoUyrBoLvDFY0z/4rG4IKXdwoU6wOlzcACgUMJPgcPI
# DATA G1F5u2dPaeRPw9FWjNfbWBnvh0sTU8fxsn0tqoO4aZDXmlK5PpKXqoXZktE9VS1HMcUzWRbvl9qob343V0mvEuYFl6GKiWjhy878
# DATA SMfLAb12K7orZ3rdizLQQcaCSP5/9t61yY3jzPec1/oUZTsc3W0CIAp3kGrqUNR1RhcekrJ2VtIyCkChUSKAglBAN9uyIiRr5sxM
# DATA jON4Y3ciNmLi7E5snBf7Zl9wbOtYli35xX4B9FeYT7LP/3kys7Jwa/SVTTJlkwQKVVl5zyefzPz/AEnVXZahcnDJeQl6G+wFEhlh
# DATA hiqYU8Tw/Bzia8F7K+ro2TH1bjK9FueUSukC2ev4yrjanllsZU8L7XV8Khzay5kD528OaNrX6ayAF2K15bIsgIswADYa/084/F/O
# DATA 6C8VcyEXLOjXFWtUF8EBW0g+oKZYG0qY874+ZTmugVC94iTMp/PtidoawVsgWCQkCsbmTTooTrksOKE4letgIzLYA/b1wh+EDTgJ
# DATA XG/hOOjnlCVHA1rUmaL4wg4XI4y1MdUQXkPupJgnjrA2BcyOEZgHFKi4POCcojYO10w0zFMWM4jdI+tiEg1D7aji5TOEjmVomC05
# DATA sVnoxWKHGBCUo4Q5SpijhF0cJWzDIWejOdCmpvPlTgNOMws4j0mAI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5Upgj
# DATA hTlSmCOFOVKYI4U5UpgjhTlSmCOFOVKYI4U5UpgjhTlS2JUhhVVa5Q7/fCpSWL1b7baeIVLYwtLzRqgwO1/8qlf2G71qrTlHm6pR
# DATA 79gIl9Gmyg3JIS4jKYMKK1IKKcv3M0o982VX8u3Cq2Xy37wzE3q16V9g6M1aGnilmQlcUpUG7pdrNgQsE3iz22i1uvOB16rNcw89
# DATA A3qrCItNIGV+LQW9VRuZAMJqEDTKC82CHvd8v7FfqfZLDc+vH0MgW10n6qcAkHFj0wAyabcZAFk1aNY2AJBlrgBAVu20u8UUQFZr
# DATA V8NG0QDI2t12qRNaALJqpd1sXjiATDfQtfCpgl/VFLLM/WZ01AsE1U1oY9kgNG8s7cd1Ti04Mq1HW1iUWfLMpssChZqyQEq246FU
# DATA WLIm7LNBlHlzxqMglgGe4/mL8Sb5VbITYFIt8UiWjEdSMmV+mWXJQl914QWlm3quRb23n9olc9FvsD23jIvWbDazNDSsMq+mlGXK
# DATA LTdXFmusneyNc74H4z50GDKHIXMYMochcxgyhyFzGDKHIXMYMochcxgyhyF7wTBkqAsUSqcf5kJeJursFnPsdOdPIzK7w2T3o09y
# DATA cKjuh7tswebQ0d7FT7uokjdNhebTZbCOxts7n0fdbXlo53MdNLVQmCDBsB0WhmSh7uTVq27awd9kVWd9cGNbordzE13Bx1sP0mNs
# DATA HcGJfWHNcbCPUL9fShHHPta8F+mnpyiprORBE+PxtuqtoE8s6acEDDvXdkdq937yMxh2Nyl9CPxl+m3nc356d3STz2RQnOjHH/E1
# DATA isfS1GQSbLL+psnwm1LrMKHnRp/WMMrzN5S+M+W9QsLpkz9G+dl7gENS2fOXY4o+EzwoP6JYsk9s+ZtfrH4dk97aYdTf3qak5pHm
# DATA nets2gLyprKEYkJJNvWCGhKnvsBu3J3P0wpjXZa42/dRxtlcvLQGqVgiVyWH1Fiw83maYSg6FGdE2Ri9rMh5LOmGdEbXrumbC6Mp
# DATA mSafq5jfkDtxyo7uy3FEaGL9IU7d/ceX/6LONAKbF13zd6iLoUgsBJ/3d9aEjeORdtj3cFySlz8WQ/8irQtfqDrCk0ndJhersnrg
# DATA Zqb235R6tosZrK561g25UrWYbVHj6VCkhIXQx9WBWxldeGWdgZu2efXUGGdIj3uKy9fuLqyan+bAXD+zrkncg8pq2h5UohAVnSQz
# DATA B1wSLT6DEvVpPmT6VF0DzWMyVuxkIk3BHkRDmi4uCxQrafRQOJdJjhnjdCZOqTPh9CWef32Jk5JkroLuBK+sZPz163Ey7+IQPIgc
# DATA EF/VB6eDPbxqEg/iMc3M1jJlrqJoxbNzhPsiSDOLGhvnjZpZJmJyStaMl1kikirNK2y3/KKWBhbMppETo5epWyDgKfUkFfmwhd4f
# DATA kVWWE9eTaNkj8sbyltW8eIRZJOB6wnroTccTlvqK1HtHNPIPRT8hVlIfRsR+jdDHccqjz9ER/UzDcSaUM6E2NKHm+lcn2uVEu6zh
# DATA d6XxdRXEvF6dRmBqZWWrjJTXm6ILZTcljDyjMEZDO+jFmRFKEAJ6ACt4tyFig6JjTZ1A5sIKPhY+ouYY9KMuFG8gug3ng0hIDcOw
# DATA ozFjJ+WnmIgq4IOS04a0em6JkpaDp2wCTxnEUnSsd68+rwOijNmNJhL48nn13djtI9zsO/xp9Z3a3FF8If78LKBT7Nw7oUp+A4bj
# DATA ap38tCwyLAv26mlxfJ4VpSMbxq9xPN3rpY3hU4a9s4SHxiVNh2Q8shZVumEa7Xk/jljbqs3moadP0MNqnLLY3Ijle2FsUhz2wsl5
# DATA UAbOkH/Vk+Xfa2HyyGNnu4UWgDaugjuZ9LJknLjCE+YZ2qbDQdB/RHml5QM5PNw27QPTzahGLxxyGbB4G05BeJ3pWIvr0iB1PkyL
# DATA tBmeFM5QWp9vaauWfHuVxnjZ98dMnWlkap+yrajOheFKIUOsHg3BspC8ZGk6WUxIFL0rTCYF728YiBG2e8Pos2loFBSpktKEDqyE
# DATA SQ/Tjl7ANRH5OlEV9xxyM+2mTpqXx9RB3etJTn5IdYdVELVUs8GQmkyiNHIVYgtVoUYNEp4s3PYjSEHOmbIq9wKWXVTIv36oJpmc
# DATA 7UpDzoh6d7PD8NNqwbWTteBXgz7bEWqqENosGhgHnCHJdIQJGCUwGLcO1dygLTqLstO54PFKDXKX5cjHiu1GudYNQ4goYqpFFkWY
# DATA jMJ2xERYUb8cH7KeoZmED8OD88hBe+w7aQUsrs/CdChVsBVUrrG5qCm4NO0acNeGzl6Resw0rB2AykMZdUAGNkx17KDwemQRon4h
# DATA y1gFlIUPqVJDB3IfW8XUHpsrC1V5jlwbaRDOr+H8Ghv6NbI1zbk1nFvjlGtCK10gF6ZRrqpshv4KU5yqufFuPHVWxjrvBjMZV3Ls
# DATA eaM3L3Ng97c6uaivmUkv72qwR05zRc96OZfS85HYGULf4m5XTIOgI3ZBxiHBu1roZ7aRTK+zrban7Ci/iG7hQ97Qj1dIpNTTpmfU
# DATA 3808vyzHNzEMjMm4J+OFz9zh4iB4LHcU5ZxcOOKjeat9J7xJhlNilenGUVVPm6jq7yaqpWOj6jc2jqps+0Fk+dNxcdO3p7EzV0z8
# DATA Ksui51vRK62JnVoVNP4sORfA0z/w9q7zPsUBmdhyI5sf48Gtl0VaIc1CHAux62B6KVPnRjS4T+Q47nUJIq3IxjdjtQ9zaYUDR0wi
# DATA mgx2LFM7o/D/t2SbtvUElSbmXYySBqQjU4aDgIZ3wHZG9CgZaJiBKSpQOovVQEpFJ1STLaGkmr2/FtISQ3LczzPMknds0Vs64GHG
# DATA QhOFFyXndaJf/CLCkMLuleE0gSB/cki2bzxIUi+qHbNe2B8ds3A8V6rp4rHtV02XgSX/Zc8WPX4XH9ISP1VgspVLGmU4saqP2LBc
# DATA Yi+GVW6xDqdjsonJpLNph/+N4YXfgDaYZRAe/Rp/L9IO/3X2hHmEf5r9MPudd/R3R1/Pvp99d/Rf6Mkf6JPiFjLjEMRCCZxD9hiI
# DATA +AQYxaMv6YbfHv0TPfQdbvth9nsKRz/5u9kPwCV+yxhECtIxD5+FGYapXunEgis8iCfIUXomp/yV3OFoJAYLJxm6s0SYLKK7VIpC
# DATA I4BhZQge1JNqo2cUhW2aja+DG97T2xhoAGC0mkMbWpMJXWCXDTdcKJWLQxuqOqJvA2dDE3f4l4X7sX3F6nDvx121p+Xc0YYcgQzY
# DATA MEq4sjus4WbFdu5Yw9cfj/roZQLtDBnEnWk/AHk9nrBmT8H7EH0/913pPi9e/MLGeHrW7H+iOEwH3FMmsg0KLpR4Eui1rGAo6JgF
# DATA oOHxVXC11TLfsp4WzvD4NDicoRvpzzDSa27haQb4F8NTeGmD+/mP7RsN7Scc2S9nYJdqOZcHFrPwabWci4ATzqUSKwAgASnOX9S2
# DATA EqvPOc4nKBCXpoLKgbamN1EnKB7efC3birVEN6ykIXtF5/NtQyKh8bKmsUsmcZtXHHk81qg45sdxLenQXHuYmOiH03HsBQPGv/GQ
# DATA H5LZELUjLI1nbIKMBRA+xsFiBN4J4Y1SO6rVWiFZD1Sc74ZBggixbdeewBUjRiJ7dYRSJ2vrqqhb00OpX45W6GiFjlZ4UbTCDYea
# DATA jaY2m1rGl2njn8bEPw8L37EKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r0LEKHavQsQodq9CxCh2r
# DATA 0LEKHavQsQodq/DKsAqrfqVSbZ+SVRh2un5Yf4ZYhXMLzycmFVZ9r+wX9/PN5md+PV+ue/Uq/d0rV0ufVZpeyauVvHJ9v9nM5FLb
# DATA b5Xb3XmMHYVVW4qxqyyQDeWknwD8mlmAX7XszxH8Ko20rOXYWkrwCxth0F4EJ1p8wEY1E3yp3MwG3yyvDN0kMxN6pVhdE3r1VKHb
# DATA JdLwvUqlvl9pDqhrzVea+5XmxjntL8II675X9eu9WrU6F0q72m612ktRlCfHDkq70dhBaYIWdrDWqTbqnWOxg0G31a1lsIMd+rtT
# DATA srCDnVq1XjXYwVa7XWlVLOxgqVpplC8cO2i2qUH4f2+j+foabp/Yt96CXaTN8bm3mYFSTb3eDKm7iYKcxG8pwLCqVuJKC7Q+LCwu
# DATA vGDO7W4bjbpAsvNuMvc8H3aAV5M/dphsnW6cQ1VtOiFTxMjNBnUrmDdULGxgNrL25gI9oqtlr+Iyb68spmSTVoLvk/9Sf+wZ93ri
# DATA 4Fy25ubzZI3ZsjbJbE844KADDjrgoAMOOuCgAw464KADDjrgoAMOOuCgAw6+YMBBm+8myRYvhpDS+Kg4or/zs0bxWqmYo5ml+umA
# DATA i3BHpmwa8/W6HJLhg25oZNf4V3Dp2gMEHHr/3//hNYv41gnDUeFj+m8I2hqFe2u3+MrHWx+yljqfo+OFGgRCP0oQBZ7yUIQlLHP4
# DATA BnHxWoe4l+l4QStBiDvmKXzid71tH2WT1HlhMoEfObzh/cev/l9EZiHt2+VS8ZpcZXFPdA0IUqPMHELMne0+7my3O9P9vJ/pPikp
# DATA 7Cqc9Z5zsa3HhL2DpmGeKHjvotrb2i5L4WBP9XT4s3M08iIoYPOH2c+bAbYoCXBaAljWX6vP6r/D1C6pCPKabmh0bV6D6zHwOjH9
# DATA kBzwGe27cEKiarEUUC+IxgXvfjRh95MWfJcKKMLl05EcT1aFmzm+H6RSRiOINsZdPouciubMKdwslPOjEKZyYOR2YBNdvtLNUzoF
# DATA a7UgZww5Y2jeGFroUZ3ojRO9Oc6MuhpiOHelvjLRohMb/MWnccso4twz2g3UDKO9oSJ/KQ01hY8c07DQhrhFFzeLkkQSAL8K96jG
# DATA 4/CGfJbvEB0auCH7tnbLEs2UjcFfD6A6A/9YqmRj82DYdyGqHQ73tRnui5ICfRKV9Am3mtWwL3Y7iiw0f1x9L2/P5Z7lAX96FuBd
# DATA Vl6ckLtyfw0/SeeqEFfuoFVQ6YptJcCVBwexiDXFUwjGBJBjEcjKAC1FSySihgfshRJZJjEPaVzbhxf5F5BnGQ+y6kWiUkS2X5yO
# DATA dwEEYah2BKJR32VDWZ85lUajZgfLhZ0XBaDNwpvYJGkCTY5pKQeMDVhQ5oyhByxB6LPxr05dcvc2Lrl7csBcrHRddO/AFkFHGDAb
# DATA gIpjT6l/J0z6CkesjqNYQll0GIqPJX1E7ZuKQCaptzWfER5DtS+Ke9N+OFFggbGKSzKKJ2cvskzKLq/M0t7khGX2/jpameqXpMze
# DATA hwAR8rEVU4RsQBRLE+l1FC1otieMLMpd6sRxMe6SNWJ4Wt3wQDSn9OA2EUl43CmLO1zSB0x/Y+aKaXRc+q1pcnj20sqm6Rkorvc2
# DATA Lq73AoDbeTGD+vqUR5X0REvfNAbq9fbgD38UHoq13wqgoOX14oE0LEwOhhwaa9QNPSqoMWhhQOWAV8UO+G70WPBxDE1IC3Ne+O3s
# DATA hZZN2aUVWjoKn7DMHqwuMz2eq15RlANxLS0v8UdgHz6GAWpCibAC++KIYXnkthon2Bvn3eby7TK+izohiJBh3BPLE8emvNGUD8+x
# DATA eMIQaJdz6PfSuF/9EiltWiLvhUq5DsPHRP2kCJdyPijUA4w0J7E2RKgv9vh4F1rAoQgSChhQtRru33hmjQBgdvNQFiXaSEHpiv7d
# DATA ObSZxYScqpgulzB3JozJi+Bns4JwjjbnaJt3tNlVyvnYnI/tlIuNK31yFyQ4LVNymelhBETlho1pXGxPEWpwQeS5jCdL7z2Bvc+b
# DATA rLH81OB9MzwTVr8fAzpLQzHdlXUppcYdhzqrbchhO9DeMgPu4nmB2rW33R4cC7iTAFLAnfpuAe6WYuN8uazBccWNIXeymwfuQnwQ
# DATA xphQkKFSzHk150BUD6TeQx3Cgs+uXmTsF7a1ewdYyOT9RfXiai+f7/MjD8LH6Ik61lP0y5rHKvzYW3T3of1MpbjGTbgSUadNU+ym
# DATA JUtt8uxC6mzX3UGPQvE+JctzGB4WbMlnpessnQAcQgex53NLC8YKFqc3rI1omqRMd6w6U2dBccL0igduCtq448WhwX2LeOyVu1+r
# DATA a/OL1bYzjwGXVGDlUpHrndXCqY+aavil2pPbztZU6E0rGXYKRauw58jCfyxd35Di2JepIqtmj6ZjgN5lYTtOWD/VEsjeACL3nBjP
# DATA KUKOepGwPQ66Ewsh966+lj/6+9kPR18d/QoQudnvFtFx/7YU/0ZfvqGnvj768ugrXPbon2/o4m/57ycAx9GV72ZPjv7BIOG+nX2j
# DATA FNKh8DWCdioN2Q4Td+VNfbbMA8/UGe+vg/3Ae70TyVksEb1X+0p49tsdR+GwQx0IfzuIx/2Osf7h+Z6OxHcKV4K4zvqHTNeN4dIW
# DATA iig7DdIFCtXz4KnwMTW0zlqE3KsQ0GCtCY//Fp6E48ilMwLTKVw2R2550VwcTK5H0WFyQQqn5vqqrx8Hk7sTiCT4RQDlePMV2Y70
# DATA L40J4rrCaI4G44BymxXduQPlJM8CNnOG6NxkXmWmU9qwUZOpgXRQZLnoisILfDS8od9la3tvGlCjmITUt70WJY9ysH7o6Tt3P/CS
# DATA UahIGTj+TmlTqjBTtoHgWpxsQJtbXkdXmzhL2+BVwc4tT4xDzznr4YKsB42lO7XR8EK4EC/PYLgge2Ejc+GE1sLlGQtSSZdlhjEU
# DATA rmZDuwiKnZUNAM1hkbgTjsChIlPGDNQmh3g2vyJb2vFgMEV3jQW8tzGDaLPDgiVFEsqXdmiP+OOQHRTi/UOGJWqzPY30VGR8vRuN
# DATA +RRtkmxMuANIK1G+WQ0TowzZJ4twLH4O9WuX5soRH3DgHUHvxp/SiOZx8tqUgXF3UvDu6XjLAQUFC5t3Ai/YLXJWQCPIjKYFk8yQ
# DATA H9DFgXRwjzI5aov3mNM+FHcN7+UMh8zRwQl5tC6AyFSVoFx1zDvHvHPMuwtk3m04ep3qYNc6s/zSZxrn4VE97TzDAfAcAM8B8BwA
# DATA zwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwA78oA8Ep+uVMunR6AV36m
# DATA AHjLVqA3ouBZvLhSiqOT02hpvtfnFEqrjUx2VarNejWcI6uVSlQAlTVkNevVzVO/ulFqlWrl07+6VDv1q8uNeqvSOf2ry+VTv7pW
# DATA apYr9dO/ulJ8amVdqT+1sq5WnlpZ1/ynVtaZdt1sXGaGZ9r1yV591gzPtOuTvfqsGZ5p1yd79ZkbV/GplXWmXV9uWWfa9eWWdaZd
# DATA X25Z2+26VK1dZobb7fqErz5rhtvt+oSvPmuG2+36hK8+c+MqPrWyttv1JZe13a4vuaztdn3JZW2367JfuVRToXnqV581w+12fcJX
# DATA nzXD7XZ9wlefuXEVn1pZ2+36ksvabteXXNZ2u76UsrZdD6WiV66XetVacb9efYu+Zp0O9VatWmkvfaxSqfNj5driYxU4OuonMcfU
# DATA BMSCy/u1TJB+o1wuLcakWqx6pWq1VyoOylWv2CsV53KjVQ2rrfpSJHvjVDT1ckpTF3+ORVNvFIOwWsvS1P1m2S9VMzT1Ob46aOqt
# DATA sNnupjT1aqlWq7QMTT1otrpBMaWpV/xqu1S8cJo6O4PzLd6kbzydstiuseipt7UhDmv7mXkgulmKW7bspjdq1HmDJrZnMhN9cbdj
# DATA DX5WeQ0fBNtsW0bN2paxEuhuhbqetS7FpZyWVbPsomsEH0voBZ344EaTfsSfoqdK8YsCvWoAF9iKJdjSQnDr8zAN0FNbTfX+NVm2
# DATA Mr+Oluw+UGu9uoaZZQC1FzT1dOfmThRkl7eLq2HrdkmtcYcvq2vs5Ga/uoOqO6i6g6o7qLqDqjuouoOqO6i6g6o7qLqDqjuo+gsG
# DATA VU8tRqXdsL1j7DtKtXdPtD9S4Y+bQqziLptt5f4h48pFVCQ/iDvhrqAr6KJss0WjTq+JyEQeNshuqVqtVfkqZnkim5bsajY6T40V
# DATA 4lz9hkapAemIGFwQEwiz7TYk8GigYCPpLzV5QTzpIGQuTHxBNee2UUhoqA63i7laZQfGEQ6qbF//6GP1343dn/wI/445mE+u7+Wo
# DATA XC1OO5ettwinh6rA7uf7wTDq94MbpdyoP6Vpf3KjnINk3I3qFx9xVHgaa+LyicbT35/u7YWJjIssQObdu/3uDYONb4dRfxtvuDaf
# DATA PT8r+A2myb8ZvSrQ+ldZ/ifV4Z0LRQIQARya5CMIzY8fRQKV9wslHSQ6Z8USwaggghfQ1BOhQ36hqjPQxJtAnm9C5rKuQaIkBMkW
# DATA BaTnTEg1ZOnqK+vMKc7gqLvCkv3cTDQgkTYnT0tPp5V85yZGFjiu5jRyIPahEgAlF1vyhmMsA8GPc1mBDqdT53TqTqJTNyfm4hTr
# DATA nGLdEs2f1SyLq6Jk543GaKesoZWNk5Gyu52VdNubQhoXwkyrtNsU2GII3mzUjlTQmN+xGqsWq2Ia7bwkXRattSBHZ+7rlW7dxdBE
# DATA XYuOuHjDtdzUz2XcVoppKfkKNnDMhHpgAIG6wTJOnlX0JyxQL8El0PL1ZMzXU92bEIuF1pRSmwNiy7OeZJwnlK0oziG08SkpEYxr
# DATA zSHkI39xl6MTPgZETWS90FOZh2mkWqXUx+l+TdlFLLeXKt2qoVGn/74xpDxtSEGxDngfUSqm+bBQT1QORaxjUfB+jpFz4ZF2bwrd
# DATA Yq0/psyVgseThsxAK3hgAaCKpzaXoQqnFgUZl1Dok54bfSxjViJEmEHF9CpzliBZlyO3VRcvOaJ6dW4sJjcm8UixDbiuxGNWk4P6
# DATA WTIdYYTGlmPoOVNda4cdq/+fBI8ErgCrkO0ZTL5Gh6pQ9eASHASHqUUlA5DEHr5q70HIjkwdNwa7BpYpxiBie8jhuhVN1iWb34+3
# DATA fRpTprUwGAZc52jeoBP+DjwonmXba1VApkFl9QKFhsqiXRQlLGyNuORYSi7oUBceGbKNEpTTCRAZOg1/0hOMVFBOs24Y0BmkrcyY
# DATA aky106acygbqc/rxIXt95yFrogz2/AucpaOOM1CdgXoSA9WZoy+OObrSzLziwsr2Av8iwqyfsVOlxdDfkx4PSLBVlIWaPsJ6PQqF
# DATA dVXll58tNdHjgA7WVg7BzfEWmVsvUwc931L1cbTMJq9GcW6TlzpqFvT527L2snhMTFp/O4ZbSt54OGzr6Cj1pVvvL5wyYw8+2Twr
# DATA hLytZ/kLp2sOAqY30mit7FeVzdjTytOcP9oYY4NtuXizssq0PDDzOqYjy5Y0DE4a7GGP6umCwXxlDcysOWo5+ObwFfN14dVphJq/
# DATA qLctlWKB2HUs4WOoXpyjiIxDMl2CFlndCvAx195x+lWagiYA98q37g8E+E25aWjI3NxYyzdQROT97KyFZcBBfR+F8ahPLfRDXvdA
# DATA XqTzD1YzU8RFkUnO6IRnDcdJgIqrQW/GWpxHSnOUVenp6KrJnzH2MXvQ5amYaTLDwE4ImXEylgSzFNVVqdJeE7G7YzIi25P1EbvD
# DATA 6w1eAov/UEdPXZSZNFvgXoCqxHmEnDwYs2p2fDCkKRv9FA0gh64r69LY3JHJ3mJsXkCRYsdNdlb8aa34+Srn/MzOz3xmA37ldOHi
# DATA /MyGJz7P4zBYtSuJ+boM/rJe+aUfXn88kn07vApOpkwYTxPtaz2GZ5wGY/o965IB+DaOAzD7GwONjdH/IXeDiFgWYKxvSBnLZpow
# DATA zxVWq+z4TTnuVzOI1Tq8TPP44+p7UepstrHffg2jeDFlvJZuUodvjJhQhvn2m9GrxyKmrWCyeaAvmnhWjiuW6gk407zqr6B/FFW5
# DATA gD0h1F4pE9ZH2jxuYaf1lZQ3fVx0y5vGljdypB3YgDoG6jvm4ojdOTZqfNLJcsblu4ndbS8hi0kv09hR3YBJ/bpGJXMHMQ55zUJ7
# DATA pp9dQLVZK5AOuB9MhzQfwoJAMskyqk36O4DTsNnFawQWZQg9+xhkZiCkpZcpeLdxeT8ie8deJGNLKHzcVqsZnqxHqKMOXUXNxAaP
# DATA QAA2hwk2rPGsg2dsYkTxWoUylMZBpOhNYEkHI+mp58ozdaCo3jHdRJLJWMs9YpA8i1zktNglj+ZwTEs4TLzCNg9iYqZVJw4FH6Vm
# DATA fh44UQeoZJQZjAxtTxTex4xCx3Oyn7dZkwXMniZRG16eKLaQ2bP/dvT17A9H/wyq9exPR7+efT97cvQbD+xs+uH3s2+PfrNIz/6X
# DATA 2Q+zP9N9/zj7/ug3dPfsD/TwX+jer45+nfPo0w/05O9mPxz9ChRtBC0k7a/o729n3zJH+0t65N/pFpC0/+jRXeB1/5qC/ZaCfYKn
# DATA Z7+laP2Rn6Qgfkt/fw8s99GXjq599SeE1InFgzAPspwgsjR3ivuqNjVTgPD6vAzMq+V31QgRaJs2J0gwdk6RGTfqh4oXpmhX1PuN
# DATA NdSe2WCp0bqWon0PD1EfFDp0dma+l3YPlw3Ptkrk4ojZqlYl1kyPL3DFTObvboVB2l2/Sl+4MrZCGuvPE5VN4TK7OtIjmdpasTCp
# DATA e0FZ2RsU2rmTsu/0YujUB4CY05g61PYrZTC7nRRRknsTKreFPeDi8yWLhTqp/bB/E3Ht8TYpsu8S20sVJNIb6s0pJ6l/qy2YtDU9
# DATA Lfb1sZF32Gs3rJ9xWNd465ON5i+G5/YSR/LzHMg3GsdPNIxfyiguNdEkPd3t+1SbykUAqk0aZXvoquRx5608PlzOOdlJSWnYY6mM
# DATA YNKTNHSxEbInS7ay+kzT80DItOPe4aQ3SAvM2gsZ6NxQyGIMxZsQqd+LPRNdAe9q5jLHZhh70mqWw3kL3m3+kQW6EyETs6KzLGGp
# DATA XhUBJZN4RNZWT1FwJ0ELGSYH7MR6SFNlANmUX+0oEX0KnaVtOCMcX9rxpR1f+gL50hsNKRvNVzY0fC/Hdj+N6X4OlrsDSTuQtANJ
# DATA O5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5D0lQFJV0rloFo9JUi6
# DATA W+4Wu9VnCCRtVpw3okfb+QEXa7XaqxVL++Vy8S36/ov5fAyrzSV4q4bnNyq9aqW23wDeqpF9rO136h1//rGBX6l6JXq0XMz7da9U
# DATA pg9euZGvVLwy/Z9+q+cbXqXsAZ7l58sNvlbC7VWv3PTKPu7G5aLX9CqNfMm338o7IbNsq3KnGtSKy9hWS+pGFfGp7/uleUBbq9by
# DATA W+1loVQWYHw2Ja2cRQZLuBbAq5ZW33KWZB4G1XprIYalUu3sMSz55TSG1fI5x7DZPIcYNmppDOu1841huV46ewzL3CQuqJQr1EjO
# DATA HMNKuXRxpVz1G2ePYbVYvbhSrjb9c4hhvXHOpXwSkJ4MQhqkJ+OZBdJrVqp+uZkF6c1j8/hKMA/S63aaYTUF6dWCalhvGJBeu97q
# DATA 0BzdgPSaZB2XGxcO0uPtn/l11n2hPMen+8J6aJFFl3EJ+Y3srEdnAttYcNlS3mPT43a+1An3djIhzxH63gxpXI+CnMR93vldZte3
# DATA LHkznG9+/V6FzJO1TdfUCtp8Z39u2Uo6gvH0xqOM5W4cCzhioH3h2BiWP+ESUGWZA5r9cFZ4ygu2iOdTtSlbGigMyytRx/LK8u1Q
# DATA C68oINZks1qzfDJRdWOwS5is4mq7uRq6l5Zwzi6TNbOIxdqmkmtVI+XsXl84PBVArV85jUoL6mTzUQcBdBBABwF0EEAHAXQQQAcB
# DATA dBBABwF0EEAHAXQQwBcMAoi6oCaKu2yd5gIc+sxBwnecYxm24k3JDz4dtiu1Jer8L7v4MY/acpMDEfGIXTW8qa8Ut4+KuVKukqtR
# DATA Hxl153tIddvOjn7c3H2TX2cq4vYwF4H/NtTd3q56wur1dm4O1+YSAHJ6xErjp94jo+Tj3VuP9RukJ6Mrys59rLoz+g/0OnuOMcLR
# DATA se2dzzM5eZMPAWtbkTN0Zy5Vw91blCA+fgljlOftaH58Dg5JKMjJT4X5o6C5V1IQvB0257LT0I+31Hk/dBRprdylUZclZOWUMdVH
# DATA YeDdk0PHSMKIOljG3JmETdjiBXLvR+rtO2L5Ly+bY1Iyiff2+pmU5CJq56hFkiQO9CN8/8QUgQIqxrtcK7Xtn7Sh84jk7uT2Mj+9
# DATA SZMIqtgxDVkhZcywfSiFxq+htxVf8RvFG+Vy8eZeYY/uhbH4c9xwm436bZxayKkAZRs6Lu/ou8PHo3gIwbagfy8YjB7E2WeL/uKz
# DATA 1wrFGiJECRlSEW3vITD9Re6Gkl405JVN3MkeqG35FI+2l4VYp2KSArwrmcmCiYA7buPDNZ+ZjXHXa3CRcuL1Lz9t3OS6uGtNZFDS
# DATA uXIRK3ACgIQbJea69oWak7AyvkYw6urweVr3b6qq8YVuAzwFnmC7ERfh7Tu7B9GQJlYFPlXO9fLx5Je/VBcPwtajaGL/JL3FnZ1J
# DATA j8Zp7/XxmGu3HEm3xmmkj7NI6sEvf4n54O07FKHgIIho9sfZh356gHFySWU+YSuKR1Yjkv5RGsrNL3i2b+eJlJHEOWteLB5fF9Ej
# DATA UeCB9KGc4m6FXkjTNN02qd8xU9klXR2fj4v6NK3LdHooMvOYDHk7ViwpUFUKS4LEGj89YoKynuOsfUVavQQjPjVzqNZp2Tgtm2Va
# DATA NtmD1k7UxonabCpqs1KA/KLEbl7HuguPrlCbGIa2bIsWvnl6AmqXoTIupgBdfoAP3jaKI7k+iIbTSXicjrV+1nRO5oKRXFaq4fOS
# DATA 0LI3RGlCl9ZJWOtjvhRtPq4LxfhDdFmc3zELZ1Dp8AJaT1aauDgpALk/mzFmPcnKCfMjm6W8ZC15w1OgIt+ZzQjtwUmzwtyaJp0f
# DATA 9OfUrde/y9/8XX42m/Fg6UTvKm3+rlLmXfxg+UTvKm/+rnLmXfxg5UTvqmz+rsqC1Pqt6oneVd38XdXMu/jB2oneVdv8XbXMu/jB
# DATA +oneVd/8XfUF/fdbDfMura9i2vBKdXV7+vociKnroUKQLlqJyBptqO97JGglHJ2hqZx0YDJCYvYAbDJP0geQWhpnujwJwc955ZxX
# DATA 5eGoDopWOGQhVQ87CDhoAQoPDAnMihgNVMv9px76V4YZWLJfxtueqkrRMIV5g1YEwyCIMMVqPLke2AZS5s++mJCDtrqp0/qpk5sp
# DATA PZ8zpZOCWJ+6LChv7kr3eV0EwtOS3zxnbqctXroU1rkSJ8sagnzy0LRU4aJAZnwNVvYKiKM+I2KBG8qbe+nOQW1ciddSz5flxA7l
# DATA Dk2moaIJlSRjaN1WCq3BmEWu4BglYwhPk1lF9hXzT3ntRcRaRzKN561d0GHEPJ13NeXwgCqoVLmRJ/RUSFGf3rGPnYhCBdoDm4zl
# DATA J+nlzMiBLp8WQz95LsLsY83IOe3Yy5RMfzqWUqZaOmPJGUvLjKVMV+XczC+8m3mlkfX0NdV1zafqHLCs9CE8AEO6jzcjpRrrozGa
# DATA JmSA5xrZ3pTmx+xqHodKA3tB3puai1EAt5TBYzXF5zo051jOWA2LIurmPhpXdTPmEYlK1+grY9iMu10v2I+jDq9+DuMoYZf4WGtq
# DATA S3eQgsfThGlFt4J3n4Zor0uhiYh6wuukcpQYg29f4pLw/kUEcmi0wKlnmbYSavTTiRhuLCMH5ndHE+EQ44L3rtLZ9gZRexyPeuyA
# DATA Ufi4MGizWx7PUw5Atxrd13JPfOruCdjWGCo1eJ0p98OJmBFJKv3cj7GRZQKar2zAGwUMNbS6PQ3QK3i3kZkUdDQaKfA2gmCX3E0P
# DATA C9u4yujtQO6yy9zDGQn0xUPkjka/S7o5Vd4BvY1Xxtck770Ado1wi/diozqPq2xuUUnALJYC1th5KnWp5JN4EI/H8YHS95bqz6vk
# DATA umi46nuSiUPs64ynbWjAMAZdfFfpId40bcJwN9B0KioMfIqyvC49b7A8P3vGsMCzAMjpk0XHU5AQ1qJYoEoRPsYgNeEhrEcmg21Y
# DATA UpvEpIFNvURMQ7q9ixPqaApmHJTqAByiYALwokchw+dR8ygbB1JITJ4my3IPVbkPEj1FZjrEwIw1pXiUzCdS7KnjSEGvSj3nlSvE
# DATA R3JUcmE67xFGtHmwyWyktXrdvHYcY5hb6VVe50TOLpSYUliTealfmV95xtf68lr6RZqVaXzn+xpeLpFGk7KwhFnAjeh838YLJve4
# DATA ZE1lnaDTsTphtJTzfSsvnWDf9+qGmX3h9Wn/jL7453f2kyIu6W2dOB4nNt/y32Y/HP09gJRH/8zcya+YcPnl0W9m/wNEydm3s28W
# DATA AZf/xgRL4Cm/9Gbf4R+GWX43+/bo7z1GX3559I/052shXKqA6UWMtfyeAv9m9mdNr2QwJt32HSiX3xz9E/32R4ewvPrztvsy0xrH
# DATA MJLYFMaiUTzd602YkSMy02p47UcTqGvIKWIzEZsOte1CphRGvYDhrTLgswWTyMwNGBSYhQGfQV3Lr7zPOy6oL4z63qdkMbIR5UiW
# DATA 6RxO9wKXjbFcWjAXB7TkeplY80ddTQV5lL0ZldXcelfVXAxv50mzJGOVhRTUGqbsNaEmMXIkyw1K69xBlrfV1qo+NY/D/EHQf5SS
# DATA msisBm8H+B+VLNi67QDHjWiUHUOeTeF1gg5GCAONGoYhGflYgKd6echzA0VBwvn50QLJ8piat9osWdacnhbR8phEOJ6lG+PPMsZr
# DATA mOVph/YXwjV7acP6xYzqGw3qJxnTL2FIl3q5JAfMgP4U289FEC6XJNWjeSh9YvZcoJZJJbmIZY7XOQNke9TGOIsUc3KXRZk3PquH
# DATA x7GAAqVvamHdnOMbcNyGGdTeJnDLjKMbUVLJMNqf7O7GVj/vgObYWAMW5YNEqIDeB0lqQsnIT5Ybdnl3KWYRDAFBE0ZDXlsytEtY
# DATA O5G8QHmGUWi8kHXbQkMq32onpDFyEJHZcNALORaBx6YJb7Drho526WiXjnZ5gbTLTYaYjaY0G9nEl23en8a6P7Nx75CXDnnpkJcO
# DATA eemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeemQlw556ZCXDnnpkJcOeXllkJelSiWo1k6LvGyE
# DATA zVb3GUJeLll5Pin8slLyKrWaR/nm+eVi3y9WPb9efKdSb3j1Rr/UKHnlxhzXku5tLeIwB36z7JUoo6t+vkF/N71mLV+p5n0/X6Lw
# DATA q794t+JT2I1qv1bO+8W616h7fqmer9ItlXyZXt/Ml6r5cn2uTKphvdVZ5AOWKdr1z/xqMV8teqWG7xUnlXLDK+7XG29Vytkwau1G
# DATA p15aDKNR8aqV4mf5UrGeb1CkSpW8T3lBMaoipvlG/RiyponcAkfPb8jr2tEYs6U2F3+NI+G1uWh9qbljARVm4tupNiqVyiloeVx/
# DATA NS1PmoJFy2vVqmHZ34CWV+uEGVpeWO9Um62Ullft1mBbG1peuVVplFJaXqNe8f3wwml5XO3z6w0D9u7P+aapqHD28gsrAG0bZNhp
# DATA kuhFnJvK10X/H/5QC7953BrCcmNnFfzNiuXxFD4bsicPngyyV1mE7KXBnACypx2QK/PIzmmVoQpjp+qf7TEqsZ3GxoAZxFZsI9Bj
# DATA t1rgKq5m36X5mrOzao05cUxOGKKdg885+JyDzzn4nIPPOficg885+JyDzzn4nIPPOfjcCwSf47ThNEJe2zyUxlfWDWiMIJIcYrmh
# DATA pf2pZ+hj6A36u7e2+wt8J5XiHd2RvULBPP5EpjUfefiwc62frWRc83cKn8bRkAL4mP4DH+qmMS8/3tLHztO4FCaPka8fb722cCJd
# DATA BXANnzUp6o7ZoaBD1eAnzVZyCuHuYPWag9XuQPULcqD6pHrhT/egNfslU1faIo6on9HC3IvjDs4We+wnNMdsmSSBQNbobD/t89nP
# DATA whlF/vuctdqXHSQ/b9X25efyl+q3b3BMPvXTGv3wUATqUNpadlJVDqMx8yCkKCTxIIQQDB+tlarGJ+CV+42JLKIbmD1fnp4cz0EG
# DATA mWzNtLHznBF6pvAAx90uHNP6QLPoHiJwqWr8ivnD5ycREV+oJnIgN0itk6cjVvM0TrOa551B5QyqJWp0aYVygjVOsOa0dtRKe+1i
# DATA hGy4T9fNgCwp0a5gDYxePIn3xsGoZ4mKPzXdtHMAWNK4/JqSobFGrxNqFosxgEDOUbBYjf16MB8EI84ca8xfpnx7LqrFH7K8t/SN
# DATA VBuhkIKe7wKEi9+Arc4vGnrhY8pHLxmeu3wwixa/PUym/WAi6uWHKnkHSOiIOvGuR/1dv38RssVT1lSaaO7MlDXA51rD+b63KsrT
# DATA kPjueCJCr8c5Gv7O911Mf7wbjhOWYsJKFfPtRRaG2Ub5ICIDfjqiBhmesxp1Pe1E5yxoKs4APFhhgIjBfc4S0XOsyXRaJkFmHZP0
# DATA kNYK8gaHxvyQ3sbgKFMApK2obpaDUkV5TA7s+qOa0GGqPiUDmpw4SlZIS7UBWNS6UpYuFVSBWFzKuw+B73DoMXhl2KaC0vJTXUU9
# DATA oLzPGYWsWPXOWtIUC0+HWiuJZ0TjaasFkXwuF2YSo5rEfcYXyzggGkfjKYS8PJ1pRsdLuTdDeYFZ7A6UbupmqMfnZ/phGRRuAuIm
# DATA IAsTkKyF6aYgbgqSnYKsnFg8bS1NxetgpkUvGDFsOMAMwxbHTkKlu6elIOfEIhm1o9UhFfoolMmMpfM4sQUgMVb2D8BPmgouZF7i
# DATA UVrslJoy9V1UCvvhEqXHTdU2ObWjW2/w0mYa79ZhOjti7nJrGvU7RotPRYYdjYtuY3V41ALQa/S2rPYzsAqflIWlLCD9YwrPNldY
# DATA RaDHrBju2WRxVnav0NBtJSULAVfvNVsIYJWqzy/Lxgj1cusO07PaT70ccw+bGn5Yg8cYS81G3ce2ZawcufO30wRVHWZ4kz+tvrPd
# DATA jwYtjig+rL6POuYYm7LoztflY3rvdUnbrTlMubY1ZTXeNjUxoqwxNDOli83A0uzVGenUcg7GHTM95c0PMlFV+ZjNhzkwF++kNt2B
# DATA 7CyQie2Ub694jwYmGfPxNpkK5cjyrXsRs5o6IcOEqLWWxUswiJNJ/1DBL/ETrEQjxc5rNcLrioYTGQJDkcPELsmkFys90UCg51o8
# DATA loHiQyM1Sy2Xp8Xava2kMD1YZso6VAe1LjcDayfIwA9pTtxn3300btN0Mc1CzFGpYwCKy+7o1CwHnhLqFj5VW3SoJ7vDqwRsG/Pe
# DATA Spjtg7iFR6j3C6VOU1E8SmTRTFHAuCzOI7usVnLC/GquzS/T5CTD3ofkJ7WLvdBkFbwJfE82jwyCSzKy4H1IY2bOY5W8iIywQ+V/
# DATA UhAx6s6FEie7VcQdpjnzNGwwxi3snEdWmY7nhBlVX5tRqheTbHoLfhwx56OhVav41VQhDiiWCTtignFfrZ5q3wycCNgGF0CrVla6
# DATA eJqNn+H92ztM/YUhlgCxJ1/IuQCOcZ/H7RCSuoyu4JueapusnqBNvgMQHfo0and5SnReIFemttmXqbkJtU5lpLXyFgbJIRb3NBGO
# DATA HiGbX6SHOT/FFkmA8bJm5E+zgvmlzWvYOzEVMY2R/fCQ3QRpHevTL6mFo7y74vCj2S01QfbEpcYaMoR6eHZY6UVUtSgq1hbUgXEi
# DATA J1Z1lKwVcUGBRjiO2kvzLTsQy946eyA2VyQbbr0X611wWnmaTTC1Ow1OEVWSihKt87twHEPseXFApCyxUTgBmtdGif13AYl5sz/M
# DATA nniM9QL9689H/2X2ZPbn2beLGLH/Z/bN7Lv87E8AgB39CgCyvwAXdvQVXf/97Hv6+7f09w+z381+8I6+ltAR9LeAjj2Z/eno17Pv
# DATA jr6mf3+DN4FFRm+mMJ5QCE80mOzPsyeOJvYMUKCHsvKDfTxtpVKfUqBHYTxifiMD1nlop7YnBmInhvI5exsx0FguaSWGy3ehj06F
# DATA 1fkN1INEIiHPzuO1VLE3YS4xu3146HBitg9FdQSXTRPLFsjFYsSiobWG+7qupfqXRZbYcIJDgKaPxVcZ6cLxefLEgokgCnpBQsMp
# DATA LFiydONu1+HENi21c2eK3Qn6baw6hrIAdpgCqoMB77TnJZA+r5N4XUwlPObCsdyfWeUASXcwCHnyi7GE1xGjX4RM3/A6UThZghE7
# DATA ttKttk4ybenpMcSOTYHjiLnR/TxGd80TO/Gg/kIsilzWgH7O4/nGiyEnGs0vaTCXGmnnQbrd6uk3nYtAidlpFcew2sHRi+k5LD5k
# DATA E4oUmFjqwsIi0Zqkvw0Ge3+UCFWJkzYJkkdqrwoiEA1xcgzH+FSWbIYSA8BIhup98LoUrKmTkp2k2siw3tY2AeBTMTbawSbA2lZE
# DATA BsISu2AK3YVossweUNYAg49gB2D1KnlEgZl4RHCOc22i+tXHLm3sIZtOxpGUWTxsh+Nh4jhijiPmOGIXzBHbaKTZ8ATGhsbxpRn5
# DATA p/M9noOJ72hijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKOJuZoYo4m5mhijibmaGKO
# DATA JnZ1aGLtammRdLUpTazbrYSNZ4gmZi87nxQj5lfLXrlZ/yxfLuZ9yp96Oe9Xa/18BVgt/zPfL+ernl8peX6x5NVL+bqHu3CH3wAG
# DATA LJt1nW6zWe8uEMYA+KoUm16J3lGpe5VmvkkXSl6jhiCrXhUYL89H2E28rtzMBlutNTqN7hIwV7logblKzaoBc/nFbH1oVeqVcEkA
# DATA 1YoVQNkiezUWq0RlGRmsVD/p81a+lMt1r0z5UKp6jTz95fuDUsWnPPKQuUXO4tUJsUuR7qxUq71qvTFHOjMPLJDOaqfglHHLMJwy
# DATA bmQWp4zqUb0ebMApC7rlDKesW+rU2zWLU9asdespp6zTaFdalZRTVmrUyrX6hXPKRuHkWEoZxhd93waYL8tRVmY3WaHBy2MY0nYW
# DATA SWAmZI05y8x0K9WfelX6U6qy0zGD5pIclRBUhDdzqqlUGcdayUx3595eqrAvkN14c7aNeJ7WILx0unKZ+K0ZwjO3aReYQ3Y5ZJdD
# DATA djlkl0N2OWSXQ3Y5ZJdDdjlkl0N2OWTXC4bsUhaHxeHqBIfJ7rvBpFfo9mOa2MDs+3gLh7Eo9T+DSXNdXePzUbgoX2maBUOVWg1b
# DATA nx9v3R7RBO8xXJRh/5By4xqCvka50p2KXBgfD+taOlfqrBWvIoGUBaSWPswVqMNZ0CBDkHLsJuBD2jigYs5gid6fo2y5Y8cnPXbs
# DATA jhs/r8eNT4PXugLHkNl9p/1d6ylbImBl4r30qPISvtZVObz8TJ3huwjgVva49TmTtuYqw2kRW5YjNT1ErnI6xYJAnlEE5JXqCmdX
# DATA r3zrDZ7gs66c1qHj6gOh0KHSm5ODsKb6HAT0RCs+wGnncG/ah3yflp0bQE407kINvzMdcwUNxgMtfa/OxPO7dQRuk20dkfHL22Z1
# DATA FDQljLKni0XSFmtxTuAn8nhzilgmWGrtc9qgZ8dtAScqWyFe3CGbbDpuGeHJF+SopxWGs6ucXbVGrM2uXE7Xxem6nNSgWoPbuhi9
# DATA l78Zxgfo/kVxoBXsicYaJDfUwOZfvpzYOdC1eAVC7QDR1zLa8DzRp6sfDKG3ECoZFuMW87Yf7e3MkYCGvA6UgnZUEKab0t8zOCRK
# DATA NHXJ0JMZRCxvWyygz6aeRbbkiHGEvZzpjyvk7MUPAaCPLdgywhZXGuy3j42vfj7tV/WFFMLVKC6Lsx1jbNexo7wmwuwpYUoT3NWp
# DATA jg0y6pi4qkdNVPX3DC5sbTz9NbGcIyip9SW0VuV0ETVyruoWJQmV6tbLstdUxVOtMdpavukl6V2ifUkBjb+K2XpdgjgbBcpiNlnt
# DATA 2xY+Uvr0CvESoNkbfcDX4XqyGzA3aNZKCR9HouLCwx16HO2C+mxKvRC0ypPp3l7IHmgAI3hlQnUQ8RgYC0CVWFUaozAHOgSgoq9p
# DATA XMJAY9+4ancQUCFTfsr+eCoa6MFAITjYM4xYKFDBOE1kJO9EXZZOmYj+ECs7e2orb2jiI3L0kCbiaCxRJ0oliVhWGZ5GRMYLRlTn
# DATA MMBtynZ6TozdzAjmzF1n7q40dxdMG2fxOot3tQl7RRQO77D6HjSLuxhkoiHLmC3nO2m+bCoFOA4HESM6cqtU994QpuDCcMPCZnvT
# DATA qAOcYTowUmjUXjtTAAh5eJs3gbPQhAWBQ3MfjeuGaap9TzzUf8CcAIxn45iGjmCix1y2wwfUwKcwoZQdEOyNQ42vXBwylf4hhdSh
# DATA odokB66qhYGTpQEhLsOeo5A14bxgggpNEb5pU9s1GTJ8zNuj8I4IUAPK9RUzApF4i/d5f5NicGp+7kgzvLCRU0Ahj8NxO8J+xwwE
# DATA VTKcC4ZF+yyhQuUlK3hvgrPF3Sh70xja1YPNxXcxwATESrjr3gkn3M9yMmDaBJM5fxsOrpnIeny4AeyTdWm8reUoTX+vE/khZm2a
# DATA vaP6fqhM5kRzT4OJ8AjWH6mg+0mO6RiJoXZqo0vMpPcQGHrKQ5hgaqMljyxjHpJasLTDTtQOpAQVPhNZuVDTLcxZ+JjGvP7hulS+
# DATA x0eKjfnF+BKdztu801MdEpmOc/Aks8L4QBc/Tx8VKScC/ESZr0Mo8SnxT4uRxknKKlUWvPth+IgpIXDLMs8Decm3qmqhFSszfBn2
# DATA nwo3BGqLcBBrR3GQ8KQ22BvGSZQskDnYEDtO5/tBTB0T52faBXGrOTEpmn3aegw6F0605eZWjQHubXZiXwAZ+l1UX70PhpprgKor
# DATA +u96mnIBlOg7GWc52iyVt9BlL4AU/U404VnZmLotCEEKFFIxa7jnFIHJC4BF3+3LO9FBcmrTxsXTrM4FgKJvUwekWzx6qY7R1+Ui
# DATA hbdo3DlndvLzPn+zuDj01CSxsTj/CgjO7PvZk6Nfzb4/+ufZN97Rl0DU0Ndv6PK3R79ZJOP8G6Nu/p2hNtm7Z39kSo5HP301++3s
# DATA m6N/UqH8V3Bx6NoPR3+PJ+hVv6Ff/kwv/KN39A8Z0o4F03FonGeALMxgNqNdK4wseH6B9MjJNlThAne52zoAlPtAWVR7ISsGP4LD
# DATA WXDCE81KZMgoD6JgCO711xNw3gmDLr/F4W8yc0xu75dNv7EK4+LQN5K0tFvkutPledj8rRg5zI081Rv3Die9wXnibniTLU17eqjx
# DATA HZ4RALnHWzFxu8PeHFti5867wSQ3bmGOyfVMe6yxU0RNh7l/6QfjgVqaSiefUSKu6IU91KKfzratzCWotKgXw7SOTBc4uBfwN+vr
# DATA 32rjI21HTwt7sz7mjnjjBu0TDNoabHOysfrF8AVfzjh9nsP0RqP05oP0xY/RUv1Mos2AfHlt4SJINSY9QkhO5hOi91+kmxjYnujF
# DATA Aw2DscpEZro0oGGwCzqcUKagGyJFohjL7Xg6FjZFOr7qhMtRdnoJ8oqD34xbo6b4mTE4MM51PXqbcTuhGzvTfqi3RPISFryKXjIK
# DATA 21GY5Ez8U3axcrT2I3G9htTZBt1wcphxBap0ME6XMdGMAm5LorIJcoAaB6hxgJrzB9QcP3BsNOfYxH69HPv7NOb3Wa1vB6NxMBoH
# DATA o3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwmqsDoylXwnLntDAa
# DATA v1t9pmA0Zrn5pCSacqnhlSvFHuNnShXPr5TfKldL2exodxvF6iL/pEIJKFfqP/dL5Xn+SaXarjSW8U+4lLLBlJtNr1Qp/We/WfJK
# DATA pSL9qXtN/zO/2vAanl8veX7Vp3eVvVKz/FnJr+X9MpUhiDmVvF+jW/L0jW6q0E0+PVD5z6UmPVryyhRCufGZDy9yxavQPeVaJl2V
# DATA sNGsFRcBMRKhPJnwed9vDPwK5QteVCsCzzOX1naz0wzay9Kq0DNUihGZH4pdUylWU3ZNpVm0KnBFvhwuqc2ddlhrd0/BjuGKbNgx
# DATA 3CYsdkylVA+q5WPZMa1up1vLsGMoPo12y2LHlGtNDkjYMdRJNIPQYsdUq61y5cLZMX1qBcfCY+A0+iK91VBeLI6LSt2iY4+deyX6
# DATA t/FT29yus/mQBnk8ksbmzfBmO9lbvCwWxnVVWLJ+ShaWh6VKryZ/MqF5yqIxQBkeRU3vnyHXSBHPpZjChGXkVeWPcY1Kshswrmx/
# DATA jm+t8agg6pRhPv1R/2oLk61XHhBX0mo2KMts1mXn2EszYmVADmrjoDYOauOgNg5q46A2DmrjoDYOauOgNg5q46A2LxjURhuEWtpn
# DATA a+eVdaMZw290r8+nLtRjOfSBS7tWT6XMqlS7tyLde+2ySbxzE+384607qZoXDqtYci5DymGl6YLpa5ZZY04+uHPD7tywdfLFnR52
# DATA p4ePOz28UmvyQk4Vv4qaC6W5NHBzsvip6k+cg146tObw5oMwfMQnHKXNnlJrLh1bzk9tLgz7SpW7JasklCFafVA5ui9Adk6fN1bg
# DATA thGVamcM7TmP5khh//ACNOfeHuJQ80R62EQpZcNe7qYC1RcgPveAXV8qjWSCqN6c6gSNHXmoX3cuQHfunhwlhg+QTDmVZAMXuJBy
# DATA Ze2593DWOjACdGh5MsLBZCHzEnuhpuPwnNXnlAfGSMenmowZZYD0cKtOiDk1SxmGLmCS6UEsifpUFF4k4CGhOndYn3ujQqqu2Rkf
# DATA 6oxOUQ1B/wDcwkHIEvK4BQtVZGj0+wXvnahrmkMOuIf+YltUKqpDRGXs9ejHcYgFq/6hPMndy0GQSHQ0UUip1XIdFJV3NDZ4c0W7
# DATA miYVWGLfVwFQ66BoSn3pwTc4VifioZNJj3ZpSFklGaBzRR/3p25yiJPvvM2AxhOWAqCRel7iZ26kuhfiOKA6xS2TVrlDxp3jZeOf
# DATA 8ZPHDjnp7PfUfncW+3NnsZ8UKfkUdYB4Md8sRK/nSL4Rsfy5gqNA9Hzo8V7eNRDJS5YPuvJyGhfBh0xFjs4bDmnLQZ2WDGltUtDT
# DATA pns4VmWqg0z8WDhFCU+V5goSuxqkFNXuRhAbXx3Lw6ABYAudhjbe9vrTQTSMpzRFNDbRkCp5DBGbUdjvQ9odY2hPKa6T/TUseO+3
# DATA RG6fDBNsuoaWUo9MUoU5YJ6NfrsdjTdhoPFdnBgdi/dgF1EQFDuqvFRrLLOLTT4+PxLyNoTDBFrqQcIS6tJCtMbzABLW43XvZze0
# DATA l3n3m9KCEjIvE16KLnjvxslE238iLsTsHx3rm8ggaV9gL0H5hvpr2AYQtqduhKo6y4bMx+R5F4mxegZnqzlbzR4ZnLP1xXW2rmZO
# DATA Pk0Jx3d5sVLXZyXAxkevLSglpPUYjrAP7TZpP6nzJsduBAZMshNNOw4L3t1UDBCncESlzaB9uAzZaRBY+oHs02TfQTdqewlN99vG
# DATA s9LirWSpZqBoLm6oAckpFsdH2vhlrQ8xGQbjseYJ8eESvAdenyVGojrjuEi7VOvcqKT8SfnJlCdL/5gCEc0VznFgR0IOR55W7qe4
# DATA 37dSsJQAaRbPuZrI55dlS4B6uXWH6Sjtp16OucNM3XdYfcaI2e/rpdEI/tBYWXPzt5PdwK0qPlh9zx6bPYzM4k+r72yxncYa2WOx
# DATA UvSd1yVVaT7IeKy9hbICbfv5MDSscRWutRktz2cw7hgnPC/4izte5aCVA3MgKd4ZbFq/LKVzFRpPOSdumwTMx1jycsQG2x2IOEZj
# DATA CJmi3qdmK+y1vNLkzInEaB4zM61BSsPYIO6E7MefwJ6F4actOEEp2c5EOCCNVGfIQkPayJ54v6ABt2D7Vzf0pXpmmxxbGtmkmKzR
# DATA EmYAvGK5mxsRPWM5Xedt2RMVT1r5TlhC91eXkK7GUkj3R+yDzZYQNWPuSMTjDuwLtDJ7ZP+IGzTwpK4rq99iB5o1EDwvqyAitRpD
# DATA fRRTDpQudjAqK+XsZWOn4OoXzN1NC+ZuMO6zqGzQH+iCuR93GcY6pFGNNVMPMMmjEXQvOzcreLf34wgzY8p749bP2a5vLpUR9S+Y
# DATA nHXULBHTwzOXhx3xSyuPtO89YXn89ery0L24lMdfk8Gy0JFN2+1pn9VksQioThKqxqEnq4qlR70UryTgPDYNGQXvLWpdhzkqQjJD
# DATA 4qgvKscD7sXiwUDkn8m4GAhLjH6KkINmvfjsBZWm6OoX071Ni+netNWa789eZRFr1ZuFw0/jw7QH02JcBe/DiKa7nSl19HuyFGXk
# DATA k/WqUGrhgalNedUOpkLHO3NZ2NG++p3YG5t2Yq9G4w7vGBjCAUSNY2g1np4oXvemg6iTx0IhS4yr8uBRJ2HDHtJCE1jmHwaaS52u
# DATA 89u8PZSw6e0oJDKe1LYJaCHDPXTmclpM0KlKK2v/yTZG2/4zVyTvb70X6w2HWoNbTH6xuHnpn6GWAc1YkB26lNXC6cUw0Z5pj1fK
# DATA Qkt6cZhBof1fs38/+nr226Nfg1UGjBl9/mr2zez3s+/p798yHu2PHsPOvp396ejXi2C0f2WM2pPZn+jZ33n0Fwc4+zZHIc7+QN8Y
# DATA fUb/+2H2jXmJTVKjm/48+wafFEft96Ci4f3y3h9mfzn6Z0dFewag3GabA295jScHGrtqyNwQLxbyao5nRrzNKoSJp1kAgIbCncAy
# DATA MtQBCJwBHegIdANFdKV6PJ7wnjE815UlLOMUgKdjLTkNyvJoCmLnO3ya7evjLuKy6WnzBXJxCDUaLYJ+vJcivniHIb98nsN9vRul
# DATA 3fQb0cTCd5wfQw2mtDq3gRoaywjO2eDwaceX1rnz094VDLjXIuMCO7po3t+jccdML3PayEpiHIZCRsKQRTLR3ak9rZjfKNL4Y6ik
# DATA hGnnxDpfObKpZDlyHLJnkQmz+pjAgIpI8BoYrCYLbLX19XK1ETPXyp4WYG199B1gzY3/5zz+awjbKYb9F2J573KG/HMf8Tca8E8w
# DATA 3l/8cC8VMZt0M8pfreZzEdy2bMJ5kOQMMdAxk+rWIULKyRnG8VReJXGdCNApGQRY+DJLb570S60wgUsrHGNpkhNNA3V6bEFFrxN1
# DATA DduNkn3oKZLJhsy2sTLXeFsNjqyQQcF+ibD9CGOTQpNxHRPuFZ8a5p1AQpuLEt5DlUyExsVLs2EyEVMB+ZJaDjcVxQz0rMmUQhgE
# DATA w2kXn8e2kaA8r/ATsE0zPszHQ4dsc8g2h2y7QGTbBqPLRhOdTUziS7TrT2PWn9Wqd+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPg
# DATA Ngduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbnPgNgduc+A2B25z4DYHbrsy4Da/Wm6Xi6cFt1W7tbD7DIHbsmvOJ6W3ka3qlSuN
# DATA z2rVfLnmNcp5v1zq0z+lkteoen6Rfil7fok+1fKlcr/W9Ko1r1n0SvXPyhW66pWrXqX0lu83P8s38uW6V/Lz1bksDZvdUqc1Bz3z
# DATA 65VaubIMetZcLLlS0asUq71qvbRfrr1FX7MvMGFlKWwlSkGpVvXqft5vDPKVuldpePVi3q/Tl4pXqXm1Bn3ZOGJ+eSFmVR+QuPpn
# DATA +TIVah55UXuXAkBs+2W6kKHF8U7O7MvCbr22AnOnKnA7GvMJu8dS6Usp+s2vM0iOVQ1q2RZggqUAYNh48nQRWevJw41Gttp3u/xd
# DATA 978sh8rir+UG1RsK44TYOG5GGhsnLdLCxoXVRqVazWLj6KZKqZbBxs2B5AQb1+w0U2xcpV2rVuspNq7Tbre6KTau2Sk3i+GFY+PQ
# DATA /o7HxpW1USAmgX5mBT8OyZzzL1Z/6lXoT5n+1Ko/tYOY48W9PaCpxCSHrcCIr/ceK3bQVzvm9jSpWizenHfmibsn19g/yPEq2YoV
# DATA MRUNwKtGn2+6VFCoWHnhlcfZYDy9nyJjkJj5EnZVaxef9nJmmXYqk0r0x69qk599RdGELKx2BmSnfdjUL5cW8HPF1Xw5k/s5OwfW
# DATA mCLHJJCtBMeRcxw5x5FzHDnHkXMcOceRcxw5x5FzHDnHkXMcuReMI6csjmwHEA0p/F3Yex9vSZujhF+T71CE4WxgE/PjrQfBGCq0
# DATA /IgnN6N5XeMLVC3ewGa6bX/nGuVGe1D4mP4b3rZOib/+QfYYHj/8bjDpFXiGvs3h/MwvVBFCerxvyaHxVPkWUlym29eoufTYijtE
# DATA 7Q5Rb3KI2j7a5M5Su7PUa/SSn+4ZazkanNNnfZectL5nzgVKHcllldXMoV45sKoEWfgsMezoA6XDLCd5Q1bZTw9PjoJDTKbl8CS0
# DATA VobWycmNNZDfENXjljCiOiBQ4dWB6dDRETjd4010j9tBMg2UbBo+rb4TXSplLW79UD6uvpc62E4cc0a/Lx+fBQXkNC9OKIJ4Z7UI
# DATA os5VEUEko2x82IEOUTDcD5JUAREnJ6l5QUG8HbPbZDoa4dwzNhrgMJo3FlnIBHgOOczOXjBqamHBo1Yd4ejwnI4Oj4ed8WHOC4Pk
# DATA kBvK2XUP59JwaRKVVv07P8VQU5OVTjVsh/EUZmRaNu1p0qOaG7JILs6gyxHqQOSq2cxJjQhYlbBLBMOAguqBe4cuIlWmVnoOfDx8
# DATA ivoBf2lLM0/OpE6dJuAZKJgPNy6Ye1TV83CrHEID3FIO5YPNOSqRUcith5uNbiAMkkHBUX+EhqN1Q3GOEIpVUAwPR2wbIsMtNQ0R
# DATA HMDaloxvUb8XT1l69Oz6rpmkXFopnbpze2fTzu3dCDtnoOExHVvKyDRBoTkfdgVO4pFuOt1oPIA46XTkqYKJxyzBxr+KeskBJWoc
# DATA t6S7G4f4yrph02GPjCqoG9gyHmcpkkzML61ErEHyhEXyYHWRmOFWyuTBOIj6opcSkFljCoW+T2CcwH6LJYc7NO2BkYeqaWiY40A1
# DATA B6VZDZiwVppJlSRSsTcRYekfitrbmQsmG/2r31bub9pWPpQ5KU1QoxFVYVMwqN2wnGnqLluEYFjzMM7TUah6jBIe7zHNB48WG3MV
# DATA MisRzXAlEj5hUWuULjynZy6KuRi/uFrHz4OciH7cebecd2sT75ZdxZx3y3m3NvZirXSCXYx3i4W3DAAv8PbiWETxtG/ryurXrvN9
# DATA 4UiDZ3vAFpxaQjfFhhG1D1lfy3ib1PIMo5mG2H/PE1W1ULrdHuwot5dumDIpRSlKqOZ505WlV4zrp8S7a8foudGLDSI2kEq8rXoQ
# DATA 8JZXvZE3HPHW64K/2kHGK0io5bEq15FRLcv6ydSNJmb6wQXXlK8IvbB7Ojc832sPVvux/EKVHQgUWBSO6e5CNXP/gi9LWVjGUSib
# DATA biiI17V84Vwva5lJKD+KAh8u0qmS3Ve26ZJekiYeiXk2ovFwIhvSr0sQZzSAxEjBYGS1N1vN8sFY3K9CjEU/sKAS3We9xqH20uZk
# DATA xsA2HHtFgr0gkl1X2BIvGCmaPRQ8A7lL62nB40LL8eBnAVlYvDINEnqVibaO8TpYU6NoKBgrhEkWsZEgxIIiK6jh0BgkHVuH0jxF
# DATA mC+AAqW9iphM98Cv5Z0C6RqmmrYOtQQl61WmspNTtlAPPbNdQO+JG7ENo/GyyOrn3vBMhxpnejrTcxPT09maz6+tudI6vIJq1Xyi
# DATA w5wuWDTD+pYZ+ibMTo4VKOTjUJYJE22Fpg+x7BJ3vldP3frqS77y33JO59bL1IPONyx9LBDhmiNcDTnhZ51ZlAtBn7/Ni3DPH9eT
# DATA ZtqOMVmQdx0O22J+G/2rW+8vnPbjHXxUiAvi5tZT/IXTsoGweHpsRdtjc3Dwg+CQpy/QczaG2R1espPJ0dAsCsKfuEchjQ5leVHm
# DATA TqARjoJ9nrsUvHu8nDXRFpS6R9lnqJVwGYszjg2e+bWuAOvhZKVpWsdGlWC+Mr3+eNRHqEn0GFvXZRlSqvelwz0u3XhKMWVUofbD
# DATA /t6UugsbVvZvR18f/YqxZCCIfcuf/wR0GWPDfgeiGH45+nqRUva/mx+/mn03+xYosr/whd8dfT37Ey7lvNkfZk8YRfYrfMcN/Lqj
# DATA f6Q/AJH9ll4HkNm39PMTRpl9RwF8j9+OvqRgvgOs7OhLj8J4Qhf+EReBRnPssmfCOkTaeOoFfwjLlevaewNE0mD8CKt8wTDMwe1B
# DATA s9Ixzx1HgUx/MMjQDBVHpXkNCXoZ3nTIgbE2+TTqMxuVWnTAuzlpYhlMBJIaYqs+dWZrqWUCkw5loHTQMttWtDqMy0aXzZXKxZHL
# DATA OpGcw0zMna+pK1xRF+hlGPfMnVTppCaOzxlexvP8KOENCGgOvDNMR9URzDYrtXOnmOnOphvxc0FfnEpJuxd2prJNpC/seEh+MMiZ
# DATA ezGP1V49v5ofREPY2kGfKjf2kdzUnl5GZ4gVNg4pYAEpREN0wWIGKstI2mTf4Js3rZqrTZxsU3ta+LK1kXf0MmcBnJsFoLllJx/4
# DATA XwgH0WUO+uc95m805J9wxL/wAV/qYybxNr3sSjSfi+CWZVLshTJHT8QjxRRuL+5m9+1xNkx6FMs9XjdBo4uwT9NYRow4GgQjTri8
# DATA Fn2UnBug2gnqEpZaNDJJ9mvyiCv13jPibMmG2DLOOVUpPMqOKV4nAz6AIOIuO9CGARVBglh6HRz4wcsfDeMDOR3RUZtLgY0ahVzU
# DATA vXg6BvuLGVRRK+ojq2DdMWiFxiPGTcFYEA0ExnOZMwQK5DSMl8OnHMfMccwcx+wCOWYbjjQbTXk2sI8vz8Q/jYV/RgPfgcwcyMyB
# DATA zBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzIzIHMHMjMgcwcyMyBzBzI7MqAzEqNSrVeOi3I
# DATA rNsNusVnCGSWWXE+KcesRnlSrPRqtcZ+uVl5qzaPICuFtXZ3MSeLPmVlpVdt1PlzGZAx9blCGcufGw3PpxwuV4oDv1HM07/qs68/
# DATA z0G9KOc73dIyqFepsRCFUpWiUCx95teLnu8DweaV/OLEh9u4cRw+rF4N6u2lb6rWFnBofr0KLplXLuWbFc+vVQBB86uUcX6ZyW+V
# DATA 5jGva5drreW0Mguilsd0IIBAv9Ror7kEZEZxSUFmFCkDMhMcW9oCKuVuvbRx/taWvKpUrKevKvv+Bb6qLEQ2eVWpVr/AV1VLdqoa
# DATA xQt8VY1RdDpV5XPOwBNB5bhL01A56R0tqFylVCs3Olmo3DxCbilULvTDeqeaQuWqnVrYKBuoXLvWDtsWVK5M723ULhwqJ7sL87LM
# DATA oIe5Ms8gPL06ZWyXhph/9jPzULg3Q+rMoyC3SH+rLKO/wf9Z3z/I1cT/qUIeBJtB3gr1dW5NPT1LA51fILHNe10+C55NVTKZcFjc
# DATA YoXr6yetBnVgnazT62R2mMfuWixVrQbDWVm1xp5biHN2WnSB1qFjzDnGnGPMOcacY8w5xpxjzDnGnGPMOcacY8w5xtwLxphDXYgm
# DATA NMMfB9Bipwp202Dndm99buYko2SX64n0Unx+GVc/sVq+NPzdW6bZR93tH/GjquHufK64dFq5CGKocuaLEUcj7qrFuLz5hby6M5W1
# DATA 5107oJ8J7g6XUgQec+lkSce+N+/v/MyvXvOriI4O7ZYE0JrSfBGFamLGcrOsQDsMw04C3p1+BpA8kSFIjPZSNzyQDmQkp/JE7Isu
# DATA 8QnGTHKQ0TjFuKvN+jFeLFkli0/bPKHbKcjiw/Z2kNvPRVQIwTVlaO/v/Gw7oqZRfKVWvOHv5IrY9MWtHutPu4PdW9uDW7t+pVJ8
# DATA 5eOt96hK8hFLDhUZpAwfzqduP6Y56+B6rbjz01Jlh2ZgHdaz2i7lPt4q4m5+TD8z+CnduHjTzbTmSJajBmwnHGtVdeA82uX4bSP1
# DATA jBr8jy//BRmb3MSVa7vLCnM7ejlbiK/41RtFnZsc6s0vdgqfxtGQnmVwoURafby25JXdaBglPSWK6ld1YeK0rDhcBID4wRAqE4ID
# DATA wPMMPdyeqzB5XSt27GpBjYfrkcmWHYrkTS5wKom8nlXQ86+sMxm55aHxpOF8jnGQjCF16FgrZ2hxCx2yZivqSmfmXRS4Pg9dmDxG
# DATA P2PFUcK+r8PUD9GAi7AMplEfRHNKEU4pYr1ShHVM0elFOL2IE+tFrNQpvRAdibvTSdoAeNeW1vSUkd2ISlxFGaPL0LEXY0Vk3Mdi
# DATA xcwp1+NSqluv7zedl7lghN6LzRtqwVwJ16/Qo1cDLivST3CynHlIRth7W428xynpm2BMlNIrqZJ+pbhMSr9sS+nXS0VbS9+vrpbS
# DATA twwaRJ8jThMTmlVxtcrK6WdutvLNDmJBLZ9jdqtc1PbHal39CsezUj3+zhqHWVsS5oL2vj7ASOnmg4i3lFEszCC0HLpVflE5kzKh
# DATA MGngNGXLTTs+5jMhU07vpuMZD4UyAbllXZ4rkPN57T2Mm9zi7bemVy/mpXLw0aOBdkzdRObN2Z9SvGdaLivpCNKTKUzAs4tEeAf+
# DATA PZG6UcaKtuRt5QyjMdOhCZ1l92c6eTaDIPyRuUUJ8FIVZu0ZSM6wngbDDVjMQTMIVmnQZEVnbCrYIv9rOSdMMjAzf8BIqFco2Lel
# DATA hyAbAnYs3+DZF7fIWhhuXuLmJcfMSzL2p5uauKnJ8TOOpypxhzEeFVxHApnTT1Xu3jATEQEesOaTaWtUekHCIlcQnGLNMSNClRPl
# DATA tEEgjksjhKbFGuYnF3PoBWyzsbHfwqO1DTDha34ownOhEGbhKkX7psRQhU7MlIYZXZQ9yWdTRHOPf5smhzTmDpnpRQmUziKnIEQy
# DATA PdIDLQPpubtIHulAR714Eu+NgxEP1aMQhrSS943GLD0mScwOe5OAscrvxmNR1lVj3TzcVBDJluUnqRVzxMKhcUeGvu1AYZCxTVB1
# DATA bOK7x+rUAVDk0Ie7Lfw0wUr0AhsvCg85CAMstQbf3rrYRx226tZGft54lBQYpIBAhBNDEIaK/8SAntssCKfwF1qTOFXWE5ZtVntP
# DATA FUsLXbbwCaxeO5D6uyZNt7HDfhiD3DqfLDETstzYBVVFU5HJLLwL9756M/KVzLYeCL4K2SBZwD8A2IvIYy25zbJtMGpyqERDSQqY
# DATA d/DextNE5YcKOKJ8uL0fRx2WpGaVNgAUJEtpgIqZGDuA1NqIT7rx7pTlU3qO9d8ITUQ5wGVSpuOMBfWMcHXclVkYdOgGg7gjjRuF
# DATA x5dNWXn68Fzc7cKnrstOa1hLGea80bRFFor1HOvPcSMMOrCAvDHXYamsNHYxvJhf6YHEToMOWdoJtcl1SbwPNLiCe00wiFhJBKFM
# DATA Xkg9QwRtL+ruKK0jer477fcPFW9FxZTdOAlXVEn3IEMqZGVB6RMOerFSR6QOEjtBqYjHPbRDKTD08fOIWjFMnz972tHCnC29sRq0
# DATA M52fa9P5pKywp6wObe/5Xw8Le4CRQMMu2aiS+r6eFnZ11KSfCUnV4wgS6b5/zfI6T6hYViH7vJli84rjS5Fiyv3Gat4oVN6FRkaQ
# DATA 1IhEzJq4b7tDw5HuxG69x9olwhWjqQrrE8ukid5Hv+OeN6LUckbvAcnsIexyoZFRvUnvlZkJbFrZnR7DwosgRXaobroe91c1T7GX
# DATA Yeei+vLUIljmYFyLCYEr1pCcF/THYYGxDPFojBqdhKaZiYJzYKarss2GDPsB7iI7N+NtJZsbosW2Fjpb2jyFlJyasii5NnAX1tkW
# DATA bL3nzcpLsWYHYUuJX9tUs/9t9s3s3/NHfz/7gSlj386+n/2O6WL06ejvjr6cPbEJY0df48oi4Oz/xuXZb+nhbxhR9o1HX57QxW/p
# DATA 8vcgk81+6/E9f2DG2T/JfUe/USCzJyCp0Qu+pn9/o0BmHJ8niNPRP4CBxryz381+oB/o/j86ttmzYstKI0fD0+LrvGRlyJtYB6I5
# DATA nKiL8+QtpuAmaPWII7XyD6CyyAx58R7F++zlCcapV8kiIaJ5rEWZvTUfDYczs23atKO4bJrZkoK5OKKZ+FSShZer6/O3yw4Cc/e9
# DATA MKERqC0DNhfSOaPNxL0kev5wrcjCH1MLHNhso8I7d67Zbc/SO09nBqYG8KIxhHSmfaZwtA7xN05TKPccqCcSQbFz7tz9gO4XTfOc
# DATA 5lTo/S4GYsL2zz7gxR5d7C/wzDasmattnMVm97ToZhsmxXHOnDVwWmtAY81OZwS8EE6tSzQALmL832j4P9nof4mDv9TPhZywUGdP
# DATA pQVdBNlsIZFMN6OsShajBcaZLCt7VD1RU28I6CnnvfXgwd37OXWwVK0Mc8nwntEx2Q+8ssPJwAgNp0RKUxqrstSeB52neszdFG9m
# DATA qoJHeQ1lsKwBgJRFbWDOUiMgCzgbjcMOfCNZo8A2BnLcTNFZeDAwhm1lHrBVAA6VmIeCnOL4J/SalG7GTpXkMOGjlOqeluObOb6Z
# DATA 45tdKN9ss7Fmo4nPiQzky7X4T2Pwn5u977BnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvmsGcOe+awZw575rBnDnvm
# DATA sGcOe+awZw575rBnDnvmsGcOe3Z1sGfNSrNWOy32rNytd1vPEPZsYf15I/QZZ67KPKaECW2rUsocFvNrpWyul4XlJNneyGRcpxFW
# DATA w+4cvqncqFYF1TWPb6pIFlvxkHdLPIR9lcajPH9orZRGozKPrVvGC6tZvDC/2TAMqgwh7SeVTsOvlxdrTqNCVafRkzpnJS+otZrt
# DATA YCk/bV3ySkJKu6DklSya18bJo4fOLXllYXxdUPLK6ukTJY8eOlPyyqXSlWgk5XLj4hpJueafoZGUG8UzNxI7eefeSDLJO3EjQfLO
# DATA 2kjs5J17I8kk78SNBMk7ayOp+o0r0Uiq5crFNRKKxRkaSbVeO3MjsZN37o0kk7wTNxIk76yNxE7euTeSTPJO3EiQvNM1EhvYWmx4
# DATA lWp1v1LrlZuV/XylNsj7zZpXqe2XjwOorm4Ep6FhsqVraJhsNFs0zHKrVmpUT0PDLIZB17domOVa2KgYGmar3e502hYN06/KzxdL
# DATA w1SbeWV2Zzl71LKb4WPyhJ1MdNup1uQ19iXbJjKhYv66eM/8VoXFJbMGL5kVGtgqI4tmmVDVgvnakGu8epZ9TM8Cl282TO+m2eTe
# DATA OBhk1uiOS656Zsny/OINeqV+Ic8X7069iKt2SMqLfCkicQUsBIKlhkXUp6p22eWCZrMJD8zJ4J3sMVqSKnYbLvieF7cLreR+Olqn
# DATA o3U6WqejdTpap6N1Olqno3U6WqejdTpap6N1OlrnOdA6F9Gce1FLARSxOgfTU8ExNYOKrlz3i5VGtV67mZmzqMf48DAe04hDMsyn
# DATA I1y55uPJUuWmYmO+ro6xQz9gOOn1Dw3nihGJFBOqV29gf/92ibGIb0avClLxHZwzl1PKo/408SDY7KkX8bMqSquev+2Vqj81b0uF
# DATA dmReSnmwHzKqc5vi8DOs8e8sC8lmGVrnTJ0gjBOEyQjCLB46duowTh3m9OowK5WUL1I1RnfWkIOQ9oLiYiUHbLThnTeWhMzV0TG7
# DATA DKChDJUM+pCBjFU4+OoxIEH9ZKabTzLINrgRloIEfYsjyDcV9Z0GJ7iaJmiGc7AE1WeEzYIlIwyKOgne9t9Erx4HRLSCM0mxr5nU
# DATA VI9PS+kEyRBrAz0AvKJiEmy/e3x89XMmsuaCFdPNMn3DmGo7iNsphBIhOZLaLdR1jaLwuOqSBpKCJ9NLJur142JeWxPrlZA/0wXo
# DATA KROPh6qQn3no3zLSn7EQQ9P7oWeiOiYsD24eHSOvA9uAizQY8ByAl2dYEEbNNds0qWK1aIaaYG8kTW9y3kGPKh8Zh+O90ApN5W63
# DATA S31tazqGbwPP0eRqHEKhKZpogR/lr5aZR8Ky3KzERFXqUAxk1sG061nBuxMP2C1GXV9OifUMO0b/KRVdUpO5jjwRjJUuUmrLpJDZ
# DATA AcVrOmbfqhIf2oAa+LwpxTjmiZsIrJgIOJv/hbD5T0o6uSpKkfZOifXIkzcjHjFFLZHXoyESN2TVHmpbg3At++TpyUs+W+pqx6lL
# DATA z+3xuAjwyaKA5nnDT5bpkC4FoGTKTm+JkYq8DPD3Bux5bSIsvYNVPdfe8aqY1sbQOKHctyL/Ma4yYsFBgERE4zOYSJkrc3MTHOb9
# DATA dNqt8YpvPXj3nZx35/79nBqHpb3wsKC03AGxlHmRCC2OoBIaaCVVVmqkUjCyn1GSzhs02I4beDTBsL2GqHhfOgPZ8LYeFnnbioSq
# DATA xDpFt6EEOlTyqBw7ThAlrBOC5hcO21AEHYYUP6XHmqPaS9W1p5fZRJ41q8q6Fs2Z7UCOiboWnBVrWkdbwRTZ4FYHDEPxZwiMFGa/
# DATA aN+zAT0+VJKYKpYF767m1CDmvDqmO7LA6wZRfzpeR7O8J8Fg4WoVz/IFssDt/trZ4M4GX2qDq0riPPHOE5+x7lYa71dHv53rNEbq
# DATA FOcceOIpNB548dVECTbuxTxIZsXHtQt9nn42HQEnWPB+jj3ihwbRQnd0pm2IyAwwFhtpY+NvZ6Ix2zsbC7mnugXSPPH11sva8LuP
# DATA Y97csKFfkSgAtsw4VF/w8nVjJU6k956M8VGEufGqtjjryd4YxzQGU8PuLb3hAxnTu6A2r7jlQ5hsSKVocbPYNG69jnde1++XwWg+
# DATA GspQVQacsXj4TZ1br6nNiVyDcx6GlS71/TGVGWM/qapNOnynGiNyngzGOS21Dc4dMMVJT8LtqGitiMe7wZDqVMe2BU1kbqcS+HO/
# DATA SxRs083YX1Si4xDi3bx4oC2v4yPy82g8mUJRnaXErTioAmYzj2srS8pznzKO+yYy749YUcXcQJU8nLBK+ogHT8qgfl9X9cSKz3VV
# DATA UNdVpVvBpV+P/b6v7bw078XkCzoDGvT1LCdl+2glcUVqT3rxtN/hdinm7BCWHzaeY2ol6upSwAWP7UuygPvx4YCDIPscPOsA4vCW
# DATA DD1Y9J/GLR44lcT8dMgsRBXSOiD4MD5QeuXadA4mPR39D8csZ0/13mNxE3F283qL9huz05mscQom0N5m9FLU2fE9+IEZqamNCyQU
# DATA IIv6dp4YgVQ/hIOdhvNwqO/tKNZjuja4LjHviitapScQ8Xz41Y17X3nWETG9npFyFXphf6T6M1nwtPoilsGngTLOQBVGYfAIJSw9
# DATA Juoe1iw74QAvsGdYCqxAoch8kLHwaAX21EzZMTb43Kx/on5Ggw0Z4s+Xbf/FF5988fFw66W/et7/o6wP+w/RYUTDKaCqo8NzfwfW
# DATA LmuVyl+pdeO5f/1itVr6q2L6318Vfb9erP2VV7yMDJiizdHr/+rF/O/HP/7xvakQItrUgUQdHmdQKbYS3oucZ+xHWkG8O++8Tb0G
# DATA L3NS+477HV7CpwcKFNZLIpVCtu0eH7bR3z8l+1B/jpOXePRCp9+PWp66fJe+6lvG5sFk2lL+GX0FR7IwHOjvUzJdXnrpw3u37959
# DATA /R42UG9tbb3EZ2xeUhssu7Kvmp1N2zSZ7IQ3usnWDu9mxMmQLTD4rlOveB1U3+vtfkQzmK2bL8lW625SQD7AzXf/cNjexkM5b4vm
# DATA 640tawfqFjuF8gg9n+bW1s6O9i8VwsfRZNvfufnS/L7PbNT4HNlD9RC9gXrHgyG/OQ0obCO3ct5HKjLL3/1J7iXP8z6fyCmSGz5v
# DATA d8gNgsevTrvY++jXyo1K7hFZmfejvWHQv7F1/+03/+btd97ZyiWTThTf+GiLrtPwsJXbGkUj/KO+f/LFjsoetTE1HI9p6PnlL/VG
# DATA 1YQDtC/wYrlsfF2dJbKHeDdzWks/38FYMInVsQqV/zoa/OArXFCH/BIcjMLrfySHhwpRcj/ohm+TXbSHQwq4vYD8uoOV7B3cOXfN
# DATA e9krLrt8i0/bLE2DvqLiegBDZlvFd/6NdH96ams+KO+Ll1CJX3qJptBwUz5kutF2NExGNAo/lELnyf/ODRQxsoBX0HEJNgB/KLA1
# DATA kWAKtb2V39rBD/1wuC0PUkKqfgnX8OQ4LGA/AW8j3h5vfXQ7/z8H+V8U882Hhes3/lP+k2tb2Rfiv3GAqdzPkbDXUfzbW28P93Ha
# DATA x+pJ+JmtHX5GDcS73NIzidnRiZBbuLJsU82fPMRJXYppxfuZhw296p/1ceBwvfBxm2zdRCaSKgawN8cd9Abojwq8+2FbvRNV5yH2
# DATA V2/v7GTyNKGYToJhG1WRH895OD1gslNd3aFq5/kb5Y6a6iqMaThWsdPXd3U8Pyp+Ij/oG7HnW27iQ4lbb3eoWLbU4+FwPxrHw4Ha
# DATA G27fR9O5brRH937+xY5ceX24L0eC7KTOV4Ig36Ua8MnntcoXdLOJxY6uNFbWWC+fyx7rlx3VeM6SSTgNLQdc+Csm69JpREM7B9JX
# DATA LBYj35/D0VuO5BbZeXhaguEL4/kLj4vFuUu7W2rPilxL37c8WR8Mk+kIwxXNLqxoqkThPz7t+ZBSJj0F7xjcptfkPH9nPjHLW+vD
# DATA T6xm+8nP6EmcWj0uZjrD7epDz1kx4ywv0PAYDjvqAKppr9PBNgoZtxRoskHdG5/zQ9ljHYKyh59GyZeqtQ2a7+tWNJY14Z9gbQmO
# DATA DW+gOF6vxe1HOF2Df6jy0YPjQ54+5WS+3Ob6iJMMKDh0ygLTI9O/oILEDizqexUtD7YM5rRM71OLRDeFfgaXlJ75wwfNkqGYLia9
# DATA APuvpLma3m+XIjsM+aI4spTpUngQwnYJxoevsbBgPD5kYbvo8e4WvXgYtKc4UG5GcnTeNFXt6JvTDKRSe6isGO5VzS073nVvy65p
# DATA 5hHtM4/RncRJAYSwbR1ODlfef/jhvfffe+dvvV/Ktzv3Xr/9QH95/X+6807OK8ZAepgwOXX0c7fDoaWvoO7pQCJPzS0MBtnaKNfU
# DATA QIl2WPiUCm5bVZlr3DTTl0zshHNGK57armUlFqjAtj/K3Ib/tjpcS9BdylP4lBf3Lj6aXC+kub6Lw16wLgv4q0IDUi98nFsMOp9X
# DATA VYJD1/3VDTxtvvHbjDktL6dpdr4zjke7t2FxLQs30Us0ZJ/uDmN6z0EeM98IIJlEQqGSy6PktrhHMwW5szRAxJKqCJ7UNq8ORbca
# DATA fIeZogd8/IwvysDOBvtJDs6CyXQcPpQtlLsPxlN18Fp/FOtzt1zMybopX9/JFqTVYlShaiMKfqrRdvb2zYYrHeZcD7iyhW7WTbIl
# DATA 5kXsE5vYvaTYF8qin6+PVvVjo0wyPZhMgnbPjusni6W27L9N89xfm+nqZF7WwN48vz/ufO7nqmIZsA0Nu3M42VbflJ184wR5a00y
# DATA JVIL2ctyAOlLzK9dbPnoz3UPFG2TsYvRWFNE44GUDw1j7TBbPJ5k06719Guv//y9D95559iSoydplrTsybS8qrq43oCAw46aAWAk
# DATA 2lbVmCdF6Ln1DLtwe7zHXv27/IsqOrkNZ/keBup3mgPkldFNadJ7L6yKseoZNuGXPkG3wRZTD/I/eDRRkch02HxuYzudzOC+gopP
# DATA zpNvPMFQ1uxjYDi91/kfCLGagH6iRvzrr73q8bQzYTSo6mpth3XBex+DduAxusfD7qUhvJRtj8anYERGzZwhcp+d+69jFrb1Xox9
# DATA 3GmNbBsfeouvd6PxIOxsoYyooj18CHPgIdlvu97Ww4cosYcPtyTSUnxX1JU4xin2QXgRbr/N/H+leol+nfP/FYu+7/x/l/HfT350
# DATA fZqMr7ei4XUyHbzR4aQXD8sv/fjHP2bhDuHVYvFFFsawxoAVXyxXxKNQQ2/1Bq572ozyeLbV71O3sMYriGWKWkV/w54m/bkXJPAN
# DATA 6q8R9MHGlhPw9P5EWUE0X3vTSdQ333gOYb4l/dVeSMoP45AMxrY/ct4/OemNBYZnLlB7yzgvOfbTcZ8iL52oTgJd43kg9TG8juLJ
# DATA RH4q2S6jZzqQqhGC8vu23dfBuqbpj9c65CIyBcNGO1ZUxuGnoVoKRN7IBDThctPv/WC0Nw464c8hfKBfvBgXM0RRNsnIhQ1l2zRN
# DATA SlLPkfS0SxKib1OPsowPilQ/J4O/5bjhCQ/fYTlveBKKDaJbvKFqa0eHJ5OMEbtNlQcAG352ZSYj75jgYMxEz6U4aD3TlZ8KUfIw
# DATA ORxgv8y2ZVdyMrdm/+fsG2/2h9mT2V9m3x59dfTPs9/S529mf/aO/o4+/HH2J+/oH2bfHH1J1/7gHX01+3b2Z7rlh9mf6Hb88NXs
# DATA u6Ovj/4r/cRP/wlfb3iYR8Cylxio4VFFR849FgYw6rflS6JsQJ7PPoxty4+XTne1v6S7yicSkukh+dyZDkaJ/i0cYp3zYZC0o0js
# DATA E2w5w1i7W9KTNfHJdHI8OWZ1JzXhHTxC9zEys9xCOs0l04Jiv5tJ0RL7YW6KiZfQ1BLRyhY4luYPMIPc5dnjqqknQmr3qAZsq0ko
# DATA ojmMt3ekWuysnqciF5f+3O1PoUSz8BpsU55/S3pXjOUFBpFp0SopZ9vnQ/dwhv6IjAuaoWVTYqb8D7sda0afyU81rb/3mj2tf+3t
# DATA e6/fefD+vb/NRnlhmp1Jh/227HNLbXD1LGPilzy78IwkFi2vwBU44UzZWSi76ZDbIP+oGrisLSsHlXGLwzulFNnggiqvcHhvv3Ij
# DATA dZ59kvmW/+TzYq7mf2H9vvPKx4Wda+rCJ5+XcrUy5kH2q61u4b/PvqPm/z+okf8KHcTvqcX/mbqA773Zv3NPMPsLdQk/0I8/0I3o
# DATA DZ7k6Bpd+ZKuPfFm3+KOr+nzt8aNzV2hOAr7kEPZ1plAA5XZEfkQw4duvXCZWVmppnRzvksV8Edb2DGa3Lh+HX2PylcTAJr69WAU
# DATA Xad3bX2yPJ+L1eJCNvyvs9+j66Ne7gk6P+oQJXmUUsoT7jIp/d/iN3SI/8iZ8WfkF32dfT/7nrrEb4yvm6ap7AfOeEtzWxl/tu+9
# DATA vKt80Hz7Dr7//+y9e3Nbx5Uvev7mp9h2cmcDEgA+9TAU2KEk2uZYD16SsidDMSiQ2CQRgwCCDUji0Jhy4skk58aVVKZSt25N1cyc
# DATA 1L0fQFGiieLEzlewvsL5JLfXo7tXPzYAKnbm3DuTc8Yi9u7dz9WrV6/Hb63MWh/ozQtYnRfQMLT/DLr5dN7uWxZPZ8HLn7/8IbB1
# DATA s3isIxAabNS+kAYbOyr1eyPE6MF/g8u5Gie9YCJwLD5mDb3d41S5d72+L6vTs3VGF3ipq40t5Ssv5O/F1V5j/fhbcu+7i/uXyyW1
# DATA GRft3qs1/76qnl4qL76VsrI3UI9TheDG1wNQp2NUJqvZPU9rcLGv1dIJeQDbV/jJ3sq+piQ1a+UZQ/fHW3e2NhEPRn5ULe0k+B1s
# DATA 5pe/+PKPFcsB9G7Hnf9UFX4KFaliijN8+Qx4APMHVbme6z+8/FRR2BdAnkC56vfPxawSkGFsJ9NYl/dhJ+txyymELzs9JtTpkzBj
# DATA L+CE/EFtLbXkCQ7qdyzsqB6//FRJObLHrIhiQwMgG0puR29jbI6GdTFOd6Gtb5Z1+nB5KMB1SQU4gxNjafiF9ixVBDYjEiavAHxl
# DATA GCzQsiJLeI7mD1UM/200Qg59pF9y4Tw8lH5Fw3j5SWTVPn/5iZoTJGM4ln6LtPUp7dv4+YWn0w3nnSJjNWHPaSKh6oBkX36aUAl4
# DATA aCiBlxu7HVttdUstjfofZj13fYsN2IpdPKxN/624gqzSF+mp558AZ1cjW9/arNrNOAdB8IhK6frWVnPr/vZuY3Vpeelhb3vj7r31
# DATA D9bf32hurd/buNN8sH2nwWlsUDp+3HqU1VcB96GXOrswtV+qzjR377+3cQ+NFTgIEsU37+1ubN9bv9P86w92mzsbt7Y3drEI339r
# DATA WLR5kj0prYL07tb/sLe7/WBnt7m1ff9vvtNYfti7u779tzfX7zXvbLyzfus7zTub995rbtxbv3ln43YDsWbRUEOrBTdXXwqLrRDq
# DATA 6lmDDPcbhrbVAhoe3qAyZKlC/bp65crqlWCJ/o14p2U2RJovf0oUpihY1QUv6Xt3UWwDuvfkEIzqvHlGwRLhniEmEBZXpkiDiqLg
# DATA QFRdBiHhM0U4n6t+Pwee88eXP2dhkN881bqWiODH/RUmvpK10NddUeN8EhrLTeFpLgK4Gnv7jnwOpu+42RtN2IcGnm6aIdt2b099
# DATA tY9gdvhdIcvXbq1NNraVhG1tkGXDXN1xHmXDYUfd6dPU6kIIRRJVH9py2wfP4s4hBRYgfoXxmdU8NDnIwIGYtCAopIA6uOHPGji9
# DATA hjN3j9q5C1Y0I5BSBXAiq29S98bD/UbtmvnxWlg2OLl+h0xWnUuKchTPeU4k/4svf4mcFR4BrwVW/FtQRaitoAQQqLSqS7/8mcOq
# DATA neMYF4H6gE95/vJwHnjEO9kITOh5ZDJyoiWmRN5MusLwXE5QaPwc5ZrfQ+dAevAOlc95QPCP+s1+ACBmwj5SG17JF+qAg49UdXBa
# DATA wYQ9t0sSn3d26yju2zwzz0fBZ6ovP6NzgzsRDItOYH8BWBTXnSgD5SwHF7UeaLw6gLprCio+FlziDVE3jEaxFOcbe+nt9d31m+s7
# DATA G3Aapfvlmv5WGmVK72VnqLOrJIH20WvPWFd5xfWr6EGr1grI9A+4csC6kRk+JwEEZDR4aGVpWlAlWSrW+bvE6biVrbgf+k9zXTYX
# DATA D7xFCgYJvATWH3mKs03hifG7whXxdgE+5iroCQTiZHI3bJM7iSrXyXFCQDvneTWQzckapbWxGSxtWXFb99TwxPaFsZBCSUnTaNmH
# DATA UZVE+fn3bLnWISTPwMCK01u4YwqHhMbDbgfhf9Ts4596aSgAC55gh3XvqWfr9JE+mMqeGhM/IzXmJNYYGDdBFVfypw19utJyrUtX
# DATA bLj/6f64hxbbIajf5HAh+odpAnRVYjjqOQ4m3dxapwrgIvpOt3/Q6m5uPbqqH3q9VoMzNKw+1zPG0r15rLsUTjxTOECVc0AvKxkh
# DATA KUG5jNOhyUsqlvECA0Vq454SukuXdEVkGwAfLzjSeP+gwhiLS97FNaEioVgZZHdx/LBCJvkDUoype8JnqDR/ET0e8AWdAje0HPUM
# DATA WeyneL2THCIh/cRzoVUTB4Kz7fWMxA4JnoFXP6Ghg2oqfgHya9HpUMDdxDmguyU5LXf7lRmt21lVjgqYaXsOd0FxcNWSL39JJ+8z
# DATA 7PpP8MXveay/41X9Pa4E3l9uwQ3DjOvexu4H97ff8+Sl2BTrdB19Hi//ztG5ssTFy+A7S4LjIYnQTXnieYI9C8U5HldBS1ZmCQ0m
# DATA EJFVDr4gAb3wI/SPrS8EXkPnE4d7G61gRNQOvVqxNLG+kA/w2v9Tgvdwup4+N4Zc6frpqGzMLQolqY/xzvsieW/jO4331+882NB6
# DATA EvXA89TBm4DJfy0vBaSvhBh6zK8LF4Oos5GqYcowoj3/HI1sv0Vh6wvSSvwAL+ricsW6WdLmwMXr9+kclxJ0ddWjIXbnuI259xXb
# DATA 06kT7F1T1Z//B1/7UFtKUyvWC596A1Bf/8hcvLVHveqZNJzqmAprUF2Y6hfteG/z5dt1bRc3WRByYRp/hyzux1pHFPAx4scwpi9o
# DATA 6GpQP4/cau22BUtZMz9prVy5KkfT7hxDNGNDewjUuEjZetkKuzBawtLhQdwOCJvs8GTc+xA2GYrR3dbpQbtV1xY9zMUg4g7KleQg
# DATA 9fXp1KMaxSiXsD5nXPz+JHtCfxlbDUWiNmEg6ki1nrt8ee/3R6FXL1vNupSshFjegORW1NmCUzOMBOzBeEYPwGQNH6ifcIINrCVx
# DATA 5911NXM7D+7uWK4LWsaBY+WeI0KENGhUc9l2Brs5lwIEicYaydF6goT+jPYoEZTaCOawJlMsDHdRjgOiIciH2CGf8uU0SdLL1MPL
# DATA 6PDv9VKvySNEI2jS0th5r9Ap0gNjd0rRcbOXCR3EtSBl7hfD/mMUBYO+Sy+GMqlN0BFaSt2FphK1Dq3qEfq+lpOk5K1OGdz3+o+L
# DATA DSXaDIBiPHQ7KtEUrpxmUl8IGQaPC1Ybv/wRnCCfKK71R8FuMSljA2dwMWaHQCtwjBT1CyZr9TRgFkDg2s4RHcs/+71kCY16CYr+
# DATA aVRYpF4Ro8NpRAFbj01zBQa9Uue99RavURx2Ddwu2Et4lPkPtat3bp6wbOMUNNKKIVlUOxHVSqmD+oFdTLUCDF0+tJG161SCzgeg
# DATA 0vJ39IPehz2I1jewr/xF6gUX8bi/1fBJTJAXqtr1YrgrAI/0CtBZ7itNcNL0SUf7K5zHcnx6cGQcow+f4N1QDKV4+PcQ7gRecQdo
# DATA HlJ3ufX5kOrk8FXIHTEsdYhhdpB7A1oDxtNgRXt6eRFhLt0vl+NViuF6FFK297Xol3gUaEUB9GBPhozwtAGdHXVUz4bowstV71P0
# DATA J7SKbF+7a9jgOe4Sj4G75ayE+aaIKqd8K1hir3NEIoGYiHm+9GcDdBx7nEUkJUMcpqXBSwg1skdJR2j0VB7HkLXTfYe76g+IjoA4
# DATA UBW03af8gb4M4Q4b43iRBKpD/sCj3fk21P/DByqz5H9QnOs3SihWV+WX/2i5GKkqFTPHu7KSztR1FETTgI8jDzQckkRn94o1cE5B
# DATA 1wTC3B4PSjeITLL01kHe70I+NTFB/KWpdxEeLMx1SCiJvN99hJmC8uYw67ZGnUdZc9SXcVIgCDhl0aQahlo5In3VSCtT5PmfskBs
# DATA HQBJiH8GFlacWVRkgPUeL+Nf/gbOHbq1PMX5fibMiHqwetMgswqPw9kdxqPr56pudVvHO/4PgJ0Wd9gV0925WmAK6GXj0bAFQBJE
# DATA CVojoeRagyUDKEIw/9Y2A2iCxz0I8aU8St3WWTbME8jkmrSORoBj3u9hAln0E73BYC0UhE5oK6YhY6mJOdhY/qZPTP1d7ax12pVH
# DATA qX1BzykspFr4XeF79Xo/JGKLrLOYGL26vxEKlzjiexrVr3Jr7r4UC2GvgYKyUJeIKzSj9sBDkFcfQ0FUR73wbcWfrrvx2zguex+F
# DATA DXeeavSktJ6cT6wmRNsc7u9MMzm4vUDvVH9m+XWhZPsUJdoXuDtBqjVu7lrnh9IGbJMfsaPIH0HN8MwYedhA8ayA35Klja7vv0Wd
# DATA G6ktkRc/dxQRrieMXayYXZRBi/TOC+6RLJXFryji8KRy007OBefmwOdb7AjHTibfSBjVlnCZGGio06uis6uZXsb2Uvf5RwSi1O+2
# DATA DWoTktOCf6bOcsKOXlJAqEe1wz+AQvnlD3UHqsHdkqLvtTyhW2UXart/eUaxkJ68iLi5l5o5B3ua5Zw8KmrNKQWyJsiGtjHXK8Ki
# DATA Dhh5BP0jVlfnnw3n2CmeC61qELxUy0ReD2zTxou+kP2Q5ASPpdhklYSOci2UtOpzRCdqMjbiNvqbIIyFI+YVK0tnOGoUTpnxUtZI
# DATA 1GZvuS37g9Dlo9KMfBm/9uoSeFOhluiNP18XuQSHg5zj5uuupek5ajcw/5I6GxDHOyvpIA0RyNm1WANsQjLqY712oPqH65C0Np3j
# DATA CXbEwlwlaQKYglbvTHBSoFiBTuqXasS/RtMHGY2eajfVJBSfnoXaKJ0Q1CVes7nnuARg1CdZaTW5QAB/4U1A7g77bZR03Ndx4rFl
# DATA cKb01g67HFWmbNnhi2uw7jAFS+pYH/wkI6BtgtEen0qdkJxJZK2ia64xXhecxTrn7zH7/ADAYUvN3IkSNW09spPDzmkLfaiLBSzR
# DATA PS7u3RB1JWxJnE6/rzDrgG3Y6iVjVs7o4xaZrusloBm67DPl7vGX242Pos1Iz+TgiiOmgOzcyCX+x969XnNk5Lju+aGIHhI7xAAA
# DATA rKL/ndsQ6aZt+1oLfu/+7Y3mzu767oaJh9nc2MEdy0wU4YHghOXO2HGhkr2Iuc5YHsrb5KYCTq2WOOB82hyK9ODYp42Nyjdfijgx
# DATA Dpc57eQAVu1GhZGqL48bGPl7cyHx+AbHKsFEevYY7pUGhTHReNIOEk4dqfWjg2/gDPxVstS/du2avRGbWZYB4tsZoUgwcnD2qNMf
# DATA 58nm3fV3NirJOKfECOAP+DgT6aJ7I9b9qc0yADRMUSMh3SXfH/dHreR7iiTgYMeFfIxx4cNMTe04w+jzDqIWQfauNt9iMSxjPLDh
# DATA 5hyMSCyg4u08dCfcd/eovp+5JaV20J1MvEnPfwPUByl+pRaTe1a0QFiuEtzZjA9tt9VrErAk6JWbLM2XaGgVmmWI+T886WAaeOHK
# DATA yZgjzBDaDSBprTjgH0JF2aQq8YVUK9Dtweaa0B5UJuRVbUOgAsFqHncApw3X9HFr2Lb6BLD9FquESa2OwSY8nGnlAsHjn9AFQyp8
# DATA /kDWUYoUe6qNvAlKac/V5fMT8ozxtEToJ2LV4z8r8Cn0LL482RoJy4GQiyHFKT5MyZ6BCecfASzWRw+/GYGGk97zjnMJqRahXy++
# DATA /B1ZsUEJpSRqNCR9EpkKvrDAxRsjSGJDe0SByZjv3SwVPywcPb93xx/zUr9ceqv+sEZ/ls+XKxTsR1/PM2jt/knOSD9A80V8qGRm
# DATA CsenaatpB+qSWzDW4Av2N3SPiHBS/O9ecXb8asrzGhTJzCNnynX6jUjfjF2CTmtkwGePmUTxXCXtlsCjQd3jByUEBXPc0mvqSII4
# DATA qL2l/eRSslbeq695YhpUHMwK7Al6M3V8v2KvCLhmP0US5uXmeCMzMtAb/Za0STxw8P2YZoG8QXp74BT/bjiGIqkf0WZyvJB/y4r9
# DATA FxSQThpfTVkWCzp3t498w4XVEdj0PnDJMPKNzrLjF+Xn6/KLStCCtSb5dCoKCZ8VzD0ge8iczKmTsYnUO9e1s3fmt8LOklN2gA0K
# DATA dm3uAL9n/SGMq6bTDa99NPypqXEKmZur/6m/cf2Zs5NygUHKvgZL4Vflo2PSgorFmL8t/ta4HcE06GdmBkShcEjCDzmg0lhLF/BL
# DATA cbwbKFb7H1GH+AOKzfT4U2DAeW7iCX3ORbkVoL+YoMPZfvBkh8QrgCp2N4/zkmzfLImR05qSiaigEdDQu9tqUjs9PVv+bpHvTKXq
# DATA uellwSwH8/mvan5oCoz36x8wsPDXQSTHF8iSPsH//vDLZyzjXHQuBwP0qtijZCfsm95o2J6j415g82aKcCLZgf6oQkt+/NsQtqC4
# DATA Qmrjb4K5+R9qSL/G4MqnL3/28r8z89bzo0Maolq3P1Fci6qApQZwnf4hUuwnqqbnoRj1mYl5YYCXRkHUGLvYb21xwKAAl2VBYXVF
# DATA 65+pKlQ7ry29cVXPyuEJ0Q22Q/51ZHd7iMhqD9FrBeFU98NZ+SdnxAVEEdVmv8CTD50R8YEYQ5Henl0spijnje678BLF3pFOXF3U
# DATA dWM/CktAykjU3K9IzscuaTN0lv8ionR9EVvPy+dMZx8HesyAdWlVptFt6cwAPHZ67gwfO1YJbkd5tgFOvluIJlkuG+s/ymcgioHT
# DATA dA1Ajz7MzvLS3iWuh5vYl5/UsicjUAXPZ1/WvnxS/e5ZL8xFGmqvB+5mcxvX5zg4QtVxPNDO9FTrvc/JNIJuqGT9A48wUubXI75u
# DATA QeeNh7Jm+ZDqHSfCsT+nNcUHUjs3OlUThd34l2ygUPqrHDtbjKuR619r9wWVpk81SilhULuzqv2VSU7H4qS0nOKBTyO2bvdzgT9f
# DATA xPKDC2rAdgttvIjVEl3kKS4wprO4StLqKx1crGcMDdZZSavNkZ5accp3dx81Wv56d4LdAUqGgqAW6wNeNF+Ox9nXtS8U/2BXTMCe
# DATA q7WzbAB/sKJKeApagQpO9rSiuTxHi4N2+LVG8LDIFafAP+Dn2kn+czSrweGOyBQJxEqpOfsNOONguKgNEX/5iT7aJUaCEAYjTjBx
# DATA qU1v/oaelT27wfdx7Ba0Ir61uHgQFOMGoEhR5Y/GLFF02jvidhGtZEdHGSoIVedLWnM4i13NMyJT8bQxFet74Mfv9XhQzjM+rIWr
# DATA b+8WT4uGi6DVsLamezRAeu7EWYchSFQoiEFy6oWxliLR+y5D5+IeIoAznVSEetfpW6tNjdcCjJoZhdKmkoCrkIowjQebNhp4RSlk
# DATA 3he4dqCK5I8UkQLEZqOdOFKNQ25ioB4CRjjcd5phufQV9aUaZor+OyCAAvF6K8rZM3REKS/Gt3Ex9pb2a0ODVoRPqssGv6iuy8jl
# DATA EG0hGpL6NToeEpC4/vv7DIfe7uBjtaaQDAAwwZWM8gQd5VrtNj5RAll21PkwjVonv/y3wp0Lm/0nivpBMP0xxmqp9fmMokC1hiqh
# DATA HfQCNgpuEQxAg3IIpvUxelD+TN6ZPhELw+uwxxMIkVz4l1+gNugPSunBuNOFRBpoRBA2n92TTs4sBHBCwITQR7g6cHHC5ADGxQNe
# DATA Dwf9Lpm44cTUsoKobwj5ULMe0AcBE7MNCvIK9FSPAIKzC8E7qsIeJj4w8WMAV6wOxFo4QgnxD+M8v3QpFvDoS182AQWcoeK6VOfL
# DATA mwElTEG/n37zmzo22ZCoPGViXFeeH0bbAZ0SZinZxbBivMnvx/rMqUBUWYK5kvWwkyl95sbNomKcTgqhDiexQPcu9t2CG1Av5OSw
# DATA 02GovOZchUdvlDEUT9SUtQzPCKfw/2InhFm7wjk3JschckddcvPezu76vVsbzd3vbG3AsgI3UzsEGRnh9PYJbP/wJGuPu9kwnfha
# DATA Q/pf6aDf784gPebCJAk786n5c6ORFFVheFC5oANi5tV8sG4UWlK/xCakXUhtacIvO4ctzxPoEb7CY9cIOTa29ikZ8H6HOHXPlVj6
# DATA gsODHe+p6YcvwdritricpDdC20iodXWCR8lMZpxpnxWbUY3/urEGuy5aIT+oi8w3KFNGuItHw11zZDtEbPVnQr6ELxxtGTyYW1U2
# DATA W/D8IiZ4Po9j0qCZ+TOO0Z8hXE9h3bPY/wxGTlexw26L7mJOi1NZg5pR851k6Jgnll/E9tBrCIQTF1umz9Ez58aiwQxFFEVom7em
# DATA 3d/A2kSAK25oAv8j34rROPi5lnrA8kfAfBekeI/qz91prCfIb2KH/8QNpHAvx3jLlVimJn4KGF1DO3CE5r0GacMridSNNvbwMk+q
# DATA v/K+eWlViA1ZQGSeisjdwgcZ4e0AXT0wPMovd6HYA1WKZYPCglvE6AnpxOo7C+ryt3zBF1tGuvfunbb3M83vGPV7fVI1f69Nqmvm
# DATA x6p6cf2N1sG+80T/vUx+cqaxOJshVI+pMJ9hYMTT5GLnw3Nk/0/JMeLHgIeiXQEsnvqnQYTEXsECgCBshyVDJ86Np0Q9WYboHaP+
# DATA r/t+oyhLkOcma5yYBt1MLyagE5ygzN/qY9KsoWLKqrIoQxQ4eNW1nkVH+6onNCroFu9aKMV/Vtyzesd6XkW3wkT7Ys3U4qMmXEPp
# DATA GkgU/BkEdRRaQgQQL140Y7740m2T0B+vT3bpj6uTv2UH/Yc6thm7BZdcDwDcJOMJ9dmRcFYdluUHTPtRX/Fgr4Kn8C3FvwbN25jW
# DATA AFbZdtyDRHKPdAfs6As4UYw+Ax3BYoacujoP1N3513g86OMD9xXrXy0mdbUqA3xCKKHCFbbdB18ZmVspjyik3YkPAghzi/PxiNOM
# DATA xBwGwZHQkiT88rydEJgEIzjNu9yHXJvTE68wUuZP4LwDVrbCIzeuxQ5NjtDJWeFAJVGShrJf9EngK+0aG8yMHAYAlazE9lpxldmF
# DATA LyMArPNM0BcUQINOXSwsfSY121PM1tJJfe8SdcxyXSUzXLKDZa6LdqUw/FL4rQfRRyb7arEhwcZPhBhAsCO4ihkBOC42kPZn8Cwj
# DATA 5OnALpJs5ifbP0yqPoN/w3kDntE5PGUB2F/sGRS3TMIJQkSIehPQfdoZFW1JNn80XZCh6bv4VbfEPLEWWIcXZaENzpHAtYCA6nPH
# DATA zcZJhyzVQbRmGORBnRKWfnxgLf30c37WNMu8/8xwL4KaK6QOB1XHuqXjRLkO6bNt6IX+4zIDT+g6bktY4vJYlIk21zGvRGyO/INi
# DATA H1OpxPRGt3CKPO1r3etpq6ck8HYCag+RN46d9qkRcF2EZObwr3Yjl67hMcl9To/BCyGTa6rhX0qAgOTtF3FiE4I2PboIhvlfcOey
# DATA xl0DlrHQ7dpi7QGlqbPA1iqYKLmeP0MvW8JQI0/jKSxz+qzRrjL3E6ggdMYTgklMeg9ycEuXO9/NzDuSHWfbfUfw1bVcwDsdgJLR
# DATA wZ5xIeAS52vwZtNJrBMxGzMtm6Mjgs/2vyYDRwQwX/Ed3EuTGOfTDgAaEz6D6rMmBHI1iT3pQK4SB7sAs7pQ6L2LNEb/ODBjPQsf
# DATA Dm2YDaHbc/FTeDP4UXskc1NvKACfq7ExpkUQSeGWpzKzJFhdysrd+xY8Scvq8wdtBtF0JoQOZyUSs+kDUPkIQXbos1CCBOjA19nh
# DATA IMh0DtYZIBKpG5Urmbh8NBh0ZLhTt6deVul6vF8kXIWEOF/o6H/WsNFimqGwUVZut5AeuhlYivuPe5Cysdca5Cf9UWj8lpjP6aN+
# DATA d3yqjxvrTjU6G4CKKT3o9NpoLqNO12W+QTD00zrVE3doLLS9Uug68Vv7KUiEr6SLS1xP27rLfowDLpZDmqx7JCo1cvTHxGUb0TB4
# DATA 75roB6nT8OZhNHYnlwWXNmiif66m3O9IDFeQfpXFkaUxSemXPgabY8oCqoOgtC/lMOtmrTzjnNX1hZmOlx647JvJ2lKgaTR3654i
# DATA 3GHn0DiEqj3cf5RRHklF2KS45y74bqDTM8+8MbGRa/jTRK9xm+XiXul4M4owM7Fl/KETXebqvuCzy0lpqVJOLiWltaTKFz/1vBxM
# DATA NNpSSjK4cmYMpx+2GQwhZU+Xih2McUzRfjKBp9GC66rkYDuPWseISMp11IYC3LmeesKtxlAGjyZKZqU+r4dAylxZ0FVLDbPXcaEQ
# DATA MTUtofWZ67qs6iqrKqqlR8Hj8lv44q1667R9de2j1vD06pp6iOfEsQfKZGdHI48akHyrL6oIrNXgpb/+4wEBEZds5W42XPtcpv4r
# DATA pccnh8Nap2/zSC2SV5f5FdIaHxtNBlC33pxGnDJN24EiSkXDJ9iYj4SFxMXFMN0OXdgWPJ+Zc+txZnzQ8I/qYNh/cub9rNKlfigd
# DATA 1IR7W+jqZj3cyOltElCjRROb26sGHCwwGnU+R4y4A47wbHcwZbDuqOsGGr5dxNZp/h3B+AgqBCzFVlJidbnWm2syMlIUvMJ/XbOY
# DATA LBbpQ6xjlWhvoyW9puCcUhKN00unbxO5aeSVmkYMGTrgD7qDUmYXnkTeJq0cHPT8EzD3IQ1IUrKx0/ybjycBdJA3SmUn6XRTwNGG
# DATA J61br8zU0bT5vIu/M+3ro9qifxiJW3SAkUSs2CsaCVBGLhLKPd0B3igRTE/MPFtFrulJ5J2cwjhkAx8Jww8ZHMP69T+pWnrlWfIz
# DATA VoktSlUEXuEOqjDsRSoX2qEkhfl+gP7Ytbgu6zIGMHF1CiYm9qEplRrBxHLzQafXA3t0lKSYtdtpdRg7H/BznFwFg+Q4r70YfoPu
# DATA 2f48ozVv5ouLlWvsx8KrgoXx8PCZBjuWbwqhlUvFsb3SPUQ/LesjkIehriuEGR5U7PS6M/tEz23oA41dHvGTUIuHLdcjDutzEUxh
# DATA q+UIFV2ckqZvGeqfH2U1J+UckS8b8WsnY6LQaLbBE7wbyYjHWQF9V1vrQUsfUuE7cb9clpakFKHGWiN3hJrW4+ROHHjc60hbb8u+
# DATA e2ikPls2EtKUaMrQEeIedcQTmHlL6hPmOVNB3Z2VTSINdZazhFXnrk9CoXSO+Iq5yDXWAWdiL0SXXl+w913cxnIN+sNjTFRi6atG
# DATA tzAX1GU6qZu6O5GLun5ZDt3e/S1yoe1BIZ8Vi1Z2ogioV2E3eX0pB+bnTEwpHEYlkEJCYSp10FEoIw6DoDxHl8qnSu4jJYQrIJbC
# DATA QVUCySYU1tz2XO8EjNn/DFtEWaoo6pVmyKML42kwS6PC/wY4XboG3+dVP3+TxxIGSQ1bHbUiD6jZ96lVxFJm11cXT0b6aOts9pC1
# DATA 7b+To3E97ur6FL+jKVAfVtg5CY1L+i1RiuduoCGMpQHYeBn5NhaDwGSmq2INNTGV1FRrTMw4sviVm0Zgsey3RhcMTFVWqbtoSyqh
# DATA 88TBu74YvG8hpnxLh03GtaZR1AL2gCfYgq8BlSD1HDguhL5AnQuwPKJ+FgYvqNstee49gZfDTFh9cM8JYlhf/gwi2XQyeYsxS28E
# DATA CpM1+DCxFaEpeI4l9QthkkpTOiZ3+Tr9NBGFEWAaCNRbR8pRUjsyF4xzdV4dnCVZa9jtoIzFvDinMzprtUV1fUR7HKg7fGvECI4d
# DATA VXnnNFNfnYJ0nJ+02v3HLt5sLYRZcP1GF/8jvUYXZ/iMmj7/L+kyOgfNmQGw06hdBM9ndDHmMerCkkpoEnYhdXdDTQcIu3XVI7C7
# DATA LrxBzE2rHkA32GuF3Ejsk9zvqTtY18/wECMNR1ugP3T7Y+sr7hEtf1h/QgwYUbzhoPYglchpReQ60HEphilDPAoH5P678RMUQdVf
# DATA OLnafk7PLkYVZnyvjPTCDD1i6HYFhkhiKOG7OAXgQR+IrlNs8BTOkBBJSBaVj21hW0Gs1r8kcAQf73AIagZYDCDmagZoKK4bUhTV
# DATA iUjnC4GJUwyfMgUIwo0AfO4OwJf96lF4CEe8i3pCIIeeWsLDExEXdnuDC5uKJXrzG4uW8Zor2Z1WpJQWsBVUU0xWtn31Ez/HMJqM
# DATA Z9Ql3Hkao+mV8odMyR3ieZRrJ74pLO0Ggn9R3jh1/v1OPf29jp/7gmQwD0gTH1mkXCfph+8x3GtnTypGEszQNNgyCNUzYXNi2XDe
# DATA TK5fghw4+J8pjuEWNgpdvl+8/InOAftrGqt64KavRRccMN5EUHJ07oy628tKotNR1JMwZQZnqINJgJKnZFFZ6l9dWpoUDtxD7VB9
# DATA 0ipRRPH2pkSCelcS8qZoBA745YgfcTSnRkWnpypONSEjXnDJjX5D1SSdJjSZznZNOWLXE65wMs2VQkqiTX0uWUA6OpdEJlDET1fi
# DATA bsNJlTGT52kHrphZA70ohSWgbpmCMFLUY458YC818XP8F5GCEy1W4E1pZfkNw5LV7Qyk+TwBXpNAeq8zfSslNPLWEJSNmDOV0Nyx
# DATA UlEXzH4t2cAEYiAsqM9yBH1HT7BumyGtBwDYgY2wRIEe3aNaHGY9lLdmebfLvRCXQxlB+yu5cfm3LV9W1Yj/5aBECPU/v3++kaW+
# DATA Mv+kuNe/CDHm9F8b+I+iNidtupP4Su6weLXuvhOMAJRi+h7eG3kgQkJskTAFqNEgGAN3WKTSandyvP2WBLa90G0ahsKY9lraBWKW
# DATA aPbGXhA3L4iYrogNgeXJ2SYEo/L33EAvZHkwPIkaZeUKlwmO+H8OM4QjxKnnhc6hYjz/6JHvQGp7YVDqVPyhTWxfJC//zGhdsKtN
# DATA 2Esl/sEnQH/4IYFWu8rC+c0nNa4CNHwWwSmqEeSSjjrQdIB7kC6mBb78Iut9gjNHsEovCpN8FUpM1ao95goQUOHBvjFz8wOWS+ec
# DATA FzoMmnRm+tBWFb9h2FolPRmLyUBMoZ9pHLmvo7KkxwKImgJXyr6ib3qycmeKEZrXAZt9nggV4OwpjqhSCFcjDsk7Xy5nHm8BXIbe
# DATA iua1RMeN65S0IigcrKwaUk7Yum4E8rmENoZL58e4n38qAmc4AYSnDUXdpNNjaqH53sZ3Itvg/443/JxUzZDblppU10hZj6MZOEeo
# DATA oNMWwwJIMUhw7UAOZMok/2TioXXNVjyYAM9NmTFvHVeAemKc7uxlkNyS6e+9dLOthDC3Yuf+XVdbhurYR6l/NGwJpIC9/cmU7Nd1
# DATA 94yHm31nqz+ksJuB+sMCMKH7+9b9bYSIXlH/S10/V6yAT0LVhV6u9tmpcZaKH4nsyOq4SFVccANCGElT44kYBSiR4uafdX4yKPuF
# DATA TkHhb8LoKMX+Jh4SexgvNRekYSF4OjOj1Lt0kDhsfBhjUFcxbxi+FoP3Ifw8Lx3ON5Pl2RNXd5lfOQ7yhf4Yrh/GpBiYbSocWynG
# DATA TgneKyA3eByIy6UpDqDlVwXe8nhxBMQw7F3si2mohoG70qsiVUZx0L4mnMr/KP/fV4UdNZlaXAE3zLlN+tjPwMPAmAl/8eUvKwlj
# DATA rEXVng6809cAHci+y7jRXaetIvw9e+XqG8/Kgv1VwtrnxOsTLuDGdb3qlLePxZfirqq+N/yusE8IAeiyx+lYf27ZhQJS0WI8YfLZ
# DATA rtRfYTPOBDS9wPaPH/4E8z2V0q3fyhRZ1VFEDPsjJQiR36LaZHVdxZ76QQHL6g8yuQrJDC8Y/II/mBTXvSeEEeSRcBkHYYU/LRZY
# DATA yjH9TYhnHdksUXDMmZHLe2j7ronwmEYKrA+cZBqgR7BjKii5H21QIjZFagd1llkIvKqRDf4Id/SImGy80/sXGKC238HC6QGRWwav
# DATA c8V6aZj+6NNZrzhLQqrimOIKzbf85QXn/vzSJfWokly6ZGqYhCnVK852dBC01Ncl1ddBF/38T9QRQiIH/NUEenNF1dxKqbos2Ib7
# DATA sLNK+om2fub5Y0o4Tuh7eY2wy06yJ6XVlfKCSYqAclcMr8/7QpH41v2d3Xe2N3aaW+s7Ox/c376Nmn9qyIueEIUf7GxsYxCFOC3N
# DATA y9s33Vd+LR644JE4Z+uLi/pH/Vx3Y/Jty73bB/Ura6sri8W1v719/95uc+Pe7ebt+3fXNyF8Pz0ZjQa5qhtIza5IurV+b+OOLWbe
# DATA +FXuPLjZ3Hpw887mLVvYkbDGw25eclbVrjxsrb3rdbhlvfvB5m3Vs/WbdzZU7zbeXn9wB5ZGiR/jLBzI3Y3d7c1bdq5b7dMOOpno
# DATA F7Bi0ZVdWSsHtX2wcfPd+/ffY4JovruxfhurjdIFa+rVRoXIRSZmI0K7W5QILpSeB63RKBv2MADvuzDxw6yG8NQZ7PwyRs01ape+
# DATA mboCnc4byZ9XsBdgjazd9dgodw8+GR/Y8pzYr1lPAgajKzvqto7zBlY5JbEt1n+5gQCrqoaQXV3GV5I5wCfMDBABAngBTTBGfB5k
# DATA 2jOPfujbMr9yAyAxMZKGf/VzJcHv19OHw4c9wH19/UL+fghYahQeN8C9h9NEsVLUnrCcXUpCsgNQO/xBNkYW6RybzqB1BhZtNTgw
# DATA Q9Tgb7Bq5dnVtdrB1TW2sulp0XhQFGnkeFBHssJx3XjSflh24XP43d6HLDCwh1brVjYcbWWnsHO+93i0NT5QfPs9hqpXPRGv4ad6
# DATA A798JF1yh30f1p28YB2jQ8m+qCS7ZwP6M1gVObG/BZUfO0AieLHOvfgUMwuQStAiyz0FKBmAjP0Behr/8MsXqKwmvS1COL2IJzxl
# DATA yjx63Qg2jXOit8nDnu1QIz1nRFdF068rGt7ZuPP2zu7G+p3mu7u7Wzv4pVrSN9bWVpnCH7c6IwI6QfZa0pFtndOsPx41VpZsJLII
# DATA MMAQecUs7iJoCV1w1dq2W10lZwrNkrtDWM+kPyZlk9ABzmgg6x6Bk6C+unuF9VusFb+IDT7StVixiDuagFYJj3gxstv4xKByKLrs
# DATA HIGIkU3JRIaYAapkvgjWwsMTVUFtoOjXaO9sLQFSBmyapeRbThnPB+FbjWR5dXnp2kqUwfwavSXAPeIpXGrdDD5RSn2a4ExVLT6Q
# DATA ieSj3OQNpzfWus1Kuqx1xCxfZxeuwv9ubryzeS+5tbG9u/n25q313Q18Wrv0Fv6rZIHgXSqShqvqdhzmC80EA/5VOJxgMHwXF2YA
# DATA rah+MtD3Gy/9eZ53a1sbd5sw7Oaor8SCbfy7BJ1QokO5XNNZ0O1E4cEHX1L28ibDdzT5ZemwheZBuOGI6Sw7NdQYVwgPw+Qjqu/9
# DATA je3Nt7/T/JsrS28o8UJNmaLtW+8qicf5UskhndPxqcgxDN/u3tnhOAH489Fyc4Vd4FttRXNAxMAaaqd9NcXg1FcCGYC5BdnSTsBG
# DATA FBT6lqlCgMQEkHGd0UmSg9pwpCdF9bYHvgPqhlNKl1eu1ZbU/1tOzUlsWZUaT2kF4u2flGrLFdNc1e8KZABu5eoseBzJdw4d0BP0
# DATA eNgaNKk3JVWa9I3ZsKm3f8MIh1CfYrzjYdFFRZGkTzFUHBjYIMuGSCwHnV5rqNayPzzlg9RQDfghaPKrF14LLXo/gUd+DI5/DowX
# DATA GE4hzOXHOu+KRORUC16lDY+4/D9IywW3Lup6ngHD75aO0nc2dhULg320uFxbBoHmXTU19eRcz9AEnt0yS1lPDrvgBwGSj/o/SEyH
# DATA 4kS5XDR7K0tLwMY6qNSi5hX7fFS6sryiFZDlveV9oLO1paXiGRJcXJ7893f42JciwCZ4QvkygL7CWSIG8sq7WTYo1fj2RsvgshWZ
# DATA oZnX4GMEz/5DImA9P6dsny8/vaG1hRST9KlOII1rWomyZcwI/++ULQeMwCi8VkmHqt0U8Bcn+CvZO1TeAacJdXCye8IloHU+T5uj
# DATA wwFR43z3WzjHdXXxNAuqQsDTSSnlAgAgJUu4rZfUbRHlBP19eQI86cbDnii6V6/vF5ZLIwd3pDnDR+rnsdPf1IaDkRNBCpXUuS4c
# DATA pWlKnCE5P18QrYx7nSf1xUet4aLa94vGOrA4HPcWcSFqwFygrQR12U3QVfQP+90bC+eqrYnWcCiWgxNud9MNsj3l3aaULyJNjbqe
# DATA SBH9sgm3ooKvB8POI/Xa/VZ3NE/wjKit8L+rVAQkyZWk37uxIIaAV9M86R8d3WDLkiKMxXE+XFQccZjRjCyejE679L41HvXRF9F+
# DATA ksFebCJ859rSWrKo/lMTH7Tb6ubbaqt1+JvqLRILqiDGV+/TbV6RYt7rHKkrSfdx6ywPvtoGGJphNqxu9dXl4gyuJZ3DEftHVh+f
# DATA ZL3q4bCf5/zEqabbJy1S8t2/TxafwASAD9Kipgg8d7sdCIFU51PzoN8+I9Fs6YZ5fzwcHDZJVqITLVldWsq998Bzp70H1oR/1RcX
# DATA p9EfdhHpjyqYTNxhqFE8fFgrvfXa46zbrSJaxmJZjUYdq70z8B6/EXwCg4UjnXw9km+Ohx38z2LSUAuF5dX/V5tF8SLS2WxuvX+1
# DATA eW9j94P72++pLWohRJqdwaOrzQxUQ3kqC9+6f+/tzXdAL4Ztp21FnWgzTw+GnTaBimS91kE3gyrW1AsMCXSeQvJI4GcVWUWzP0Dw
# DATA /nNpuexlI9Do16ju2rHaKmrF0YlVV5T2WqN0wlWZuOVz1xwIZas8GvXJMnzgAvbjeJkta7O5m92d+t+uaHcD6TU2h2GchyLs1BIv
# DATA Tr9104b7udy5UACDQcfd5tajq3XKDUFeWvoq/IKSvGHmPcagZvhU4yxCdjPPgq16ECETsJ9zR4TLPzgjkwOXfrkXfrvvxdv3B9rY
# DATA rb+n66SkiEjurFKsNBAekyDBzvMPtKM55SV5mgBti8kj/zfl26v2W6DlSNEnoEhTl+Vy+A7T1+G7WJPe+GZbuyV50+CX01jFPN+B
# DATA g8DMbVahbUZ1w19/Ru1mChUjzr8/ziCUgozHY710+Gd0ZrSzI2b8c2ZJQ+xzgctJ2gQVY0iEBLY/u1jUU4v32AvEMqYZr/L+eaGj
# DATA JgJXNGN+lqJ+QUDOcxNhcJEMsiY7SxG6L+yar8OFYjYQhdMqkwJSlu9+gRY1ZLFFNn+afFlHgmlunkM2SrpMgRhP4c+far8AIcVD
# DATA IHaB1xy7+TzX+Ui/ePkjjp/HCPtZHgCt0agFBnEfqszw9XJB8j/9YdTCKWolcy4CDwgzri7gsEfzlYCVsjWpqibFraR8IqXU1mRK
# DATA rl7b88JUvbNPJHRxjOVJsz7I7tRFSSQ/yw9HIU4cPw6OkIjlmUoWmpltA5iIEYNswjyMGpKXSwdeAKCI9+IRFH08RPb9EP10H9Zq
# DATA lx/W2p3cnjKVBM08pHAdaghP4JJLaeySHVqWuDvatFSetr1oB/FKMIC7GX3oHINpLvy8acaVRgc0S8D2YCuZ/mphQJB1aA0Tswlb
# DATA ALy1A84d1z0EWzYUQs4nGDGt+5EL1BZcdn4T87voqBvJCPy0nENQP1eLuBR+pY/Zoq+PHzenVxDuSV0ewvlHSPam8m8lS5HEZ34f
# DATA 7IdB71QF8Zm9wF7/ve1PoQuxPk5jshFNz56dWHA1AH3jcsXUPOUzOaPiS3+oYQ2aIMmPxqzTFLK0jDQ6Z/pccC4B+hN7Bwjaj8nU
# DATA GIGoh1VPlpQsJQeqnkwWHJ+OiFDPfiC6nVmpcgMjr9mx4AsVEaYWInQbbyxKUSRJQa46RVZPMToTrXvPUYH3OdEQpX3Uaaqfs/0v
# DATA ZFmxvNXmnIbp1B1bKDpzYqsXDrri3QaDW3RZWN6mX7TIWQzmTB0hznTFvysVCCEs7SHTFb67ofhYI3cE57Qwo562xry2TsdtBzSd
# DATA 0cW47mUXJEc6T2Ry/IXCKzvgUnc7xycjfTWo8HHVBPVWg2N5wIdxUT1fVJUvwneL0APwK2u3stM+5XfQhbPR4SJdXRbpLceF81RA
# DATA B/rj0WA8KrWGx2PweJJxLIFJhf0nyZuYf9SG4579GvAZBmqUWZPqRWUvOVnoP9nCsnylXKw5F9XvUvmNJwNIeDhDNrO7ClTfn7oS
# DATA M200uCKZ7oI1zUX44DHhSoEZ4WtsT+N6c5v5qK3GWQNF4aBUXjALRDRQwnv2UQsCPECKCvJOCVJJFhNTWv2tivuyrwtZNGWM8QAB
# DATA aguHZhtS988ae8WEYzSR1WS6dUfJ8mQ40NQRH7WoyOH1ul3gEWmrS7g5fOyUoxqliESI2Wt+RIaSL5/f0CMjqc9J/2Ovso9bwzbp
# DATA h7jHunX7Tm94taDoeSfcXni/7aWdAXxT/R7+F/USWBxdmU/6j+VwNGSCqW8P/8KJoL+A89FLRHkea2+GdgYo98C5xENM3aCqHwOO
# DATA Ss4ODuaXEwZHlRaq5+TkFRELD4KqEgoBr+MiyMIsbYPe7eEw9n0iLk6OVat/uwpw7stXAJHf1PfqF7vfJ3g2/xANZf9AGbKjA9Oa
# DATA gjlJuahDBZQadkJN+5RuiDXXVhbKeF9Khy01M28QaQiaJoUbXdHCMbQOgU831bc0gJW0eEa316uYBurjlz9B0LIf+gqOXkbaPrwt
# DATA 1kJeYhprrMjs1bfxOBN9nm/TIk6gGlYlYVcFnAa1Del4TAU6AezHKtjNWyC/pufntR20OtXYl2EyATCD0sr1CgioS+XAs9IP+JGN
# DATA cGRF0J7a8sMR1VtJVlfhIi6ZmEhFoOn9u4/eKj1sXy4/rMl/VG3MYXjAITwu1QUA3W4CCnxeO1ZEMwBpCczfPFdFq1zFdHikO/SX
# DATA l9dpA0xxWbJy/TKYlHUs/EptdbW2fNkq54XsEjuX6LXLSOUn4mhxM7yT0EMawcHVEezAnLTdqCUvJl/uvvko2JE3knvru0xzv8F0
# DATA 1U9xc4pE1VokQ6FrCnlGOnukhJ3H6lipanh64tG9Ix5CfN8WD0d/mHB9gbbxd3oI6qGXQP65QV+80KZju340UH6Kstp8C+ecOSzt
# DATA BmKZGv7s5pG9eg9s2hOA0EStFnjt5CJmnrXQ2EDU5hM7qqOtd3o5uNCkBFmrjmgZiWZiR13NfgFYc5HxiG3NcxiObpPhaIa5aANv
# DATA f0ARrsVntrHIfOnbmcKim1MNQhcBkOYfr1CNXiaspoDG/r9sUJoiyRSaBBwTD9xVPkf0R+BVf+TiL+DENtGEr4ALdyNxqvfSEKPC
# DATA VKP2Es6mzsMKM+knxIApjjoMx7NywzSjIYUv5kosH4/6MHt0xvaPjtICQzOyQpD4/oieIuoI7elZUF+hZzZyw09ADgHv7B9KyMzf
# DATA QmBmzNHai4KOYaOx/66TGK+SXJqeOwDSU9vcCThmOBxggPXw5jWfSwC7NvgQg1Fn/ojGIv7dK/SDlATx6rSa4JYEaY342hk1gvG7
# DATA ryTvZWfkfQfulej740R120nspTE3/7DJEpgwMqrStcBk1GL4CaPw2bv1TxSR/RrNDGYmbyTFQI3xHUXAVE4+cSUO5eSE+7X0MZV4
# DATA nb1RiZsDoT1ZV/unPh3NgwzMnl3y5U9rapOSj/IZKkNUFwMqivukEEs5UuztpBTDSTKmdAMUYbxuU+P820hXl5aWyOz+5KxhAscx
# DATA nIGcE7G0H6lXADPhPUZ/SNXCMraAe0Gx/iYGcDV472FL9intBEobC76JCIEnAhfkO6p+bW1VP+30DvrjXptfXIc3MgucrNPyS1m3
# DATA DMGIxxIBIT7jJWZHf8tGXQd4DCtKywuzQojdfnmBIEZxLFYk6NgviRf7tnNAqY145lu88d9iQgDOzPyVdNd2zcRf7qGjaQx6nOO9
# DATA /CWNLGaI8wwY5dQEgZSvRmF5/o09uH+arG9tVpz1eQHxXoTT8zT5m2HrzIYifc7Q5Gim+DEFIgmwnVmTQ4tUOFluDI6Me5sdcYPD
# DATA OjLjSgp8b/leYyE8xfXMnNx/wLTcT0NqSUwgUC358p98yGvHBYa9qWF2DQnVBOa6u+UjydZ8XCaNgIutAt69kl2b67fvbt5zo+/m
# DATA E04sim5ETrEQZUGCgyAvexHqWXH4Yrd/fExXq3PhYgnXLAKyAtFsoBGIzpUo9KQK3qxQaHUJg/DgERZVj66k7CoK6o2+TjiHCQzh
# DATA 9bjXBSE3H/UHgwzz0nLzkACG/griYAs9LTXKJeOCtCWg0ySoZtztnHbY77PX5/6ep3n/CHq2vLR2/cq1q6pDJ+oGbR9MJpP5cLqU
# DATA mKR9NmjofJg1+EjLeo8IARBxz+ySLiYQEfEoLe9H1VSwXHlj7ygVbuwcDFjHAzH+GScFbuwxBkqVQlvIQxh8gi00CmEr5vVFtcqL
# DATA ahSL/KCg5nYGOBZ5s99rSOiO9gE71PbaCFGAyf04F9CJ2qCjk7N04qB6ECTL7I8m0W7Qa8zNq/oxUhQGGFjprbu3qzvvbty5g7q8
# DATA 8bCbVI/yHXRSry8ugvtyF2QLmLrlRaoDkU9RtanmBF12l1BvwYYwJOqcAElGQ8oyfJXO3+GoOciGnX6b9kIu4UlCnhJgg0Ck60C9
# DATA axOCRGoYiFClt1ujFgTixknLhOHXl6/XrqWvTGRkoD45RTf1RnpleeX0gGrTQAtqjnf/Fob5YPcWrKOlL91D63wuMHimNDfPAg6O
# DATA m50cdIdnSfVB8s1vnjtoBpOk2nYe3r45CRZzddZarixNpBiraLJgrmnH8Mapv1Fbrq1VW91Bp5d9m8K86leuXlt5I7t6/aDdbi2v
# DATA vnF40F49uqrerF6/en21fbh6ZWV1deXK0eGVa8vLWWu5tXrtjTdWrx8tH6xeu/7G6hGInvPu26KJZaWy+B5V46zDVtsO/qJfBEgD
# DATA GmIKpKanipefZqeKZqoDDIygd5nakiOjC4dYA+oX/Pa6xv9guIFfXO0WPDCuXbtGr4C7wV9LhQMqJhML8FQ97CLcUDWfoz8DOGz+
# DATA PCoROHCCBapSakodFodMUW+QKPPDfx3FYXhb8RwQ5XsS4IqBLIq/xIgtHartvwh8aCKfNrRIAf4dwWsAdrq+VEnUxWZSiKulZUMp
# DATA 7JKNj3z4PmPxyUTdx0RdfGjkOwqsd+SvFyQrplHUpXxP4kwFPsf7cV4QrlFIvSS1NM4vXaJv97Qcg7RX6P0czYkbOQKncHr5veb6
# DATA IBkeEZKz8z6272IiR7DCIH0sR7dtXEB4tYN++u6n1MRq34dQLCzzHWVgi3udj387Huj7oo6MYDng9XJtdKLua8PGm9rlI3vSGZWG
# DATA tf6Hby3Vl8vl2iGa9kplr4R6VcS/HC5zZRaXWV6JCBYrrmDBJ4ROFwoI3l6GI81wBIO03NoIdxPPr+YJ+RKSWqVesFfobcGuoLf1
# DATA ldrycu0NPhoDKeKd+7c3bj54BwZ2Ou6OOmAehKDTJZAqmPLS60v163AagsakTloT/efiuD2YJlbEpeBgj9yCrhJOL+jF6uiJhf1f
# DATA NK/qQzwT8WkVJrW+CP+1z9i1bJH+lUpV0biGUz8XFSHuuleNj8Vu4rzOKd7EYs8mEr9d/wlrTQ0Cej/9JXwxASwWVRxmCSOrTqrF
# DATA vX1h1UaQVLGLIyG3TiHcknPfiWR8RSOFU+vVZViWpRuOHG20afZmz2OsTCEOJTxosogGVKaVJPhGXV5z56P+8WI+HsDqIJ5hrMsh
# DATA 5wa1+iLMg5a+Yt1gtlfw9WF/mBmgzNjnsI5uqf24aIMKPFjDGB153j4RjR+eBRQ0Lt6Xw1uQptt9jZEYjAzhUoqXZNTNYa8WHfAi
# DATA NL6Ic+Hb+nJt5brlWzHiXLgYl6HAb/L/tGyGgp/Rq6a9yN5BWAgZznTO9opTc9FaZ++AC1b4+PFjXWEsChz66LFPwbLkAr4qf5x8
# DATA FZDgVu82GxQ8QAUPySOSQA5ENQ83HH75Vfu44AjzHAEFp0lkUYnBiupyu/oVo87CFDTwDwXaL42QQLPx5Izm4slZ2F0CG68nWo+e
# DATA 9h/3srboKRpf9WKV59S5sRlSCqcPht08xFOeivZ3oduXzJBy7rS8RWmuySzkvqGxBzL0tE3kVLALcAoPxp020+FY/VmD/6yVymUv
# DATA fiOauU1z1qmXnVheRme8Eqer4RoMyBKigb4apGR2bCVlKrJJthKvlGNBKRccLbPtFPXYTISAYfvTgMA80FCJdm/gRSXuMuBplKzH
# DATA N3+OGgcQ5HNAGSpRXgbYJ3/9wW7Tgd6EH9sbtzfpL8SblIiR8LcGgkzL6F7AAZnnLiqnKnd7c3vj1q7+FaBqVmKwmPDQwvOqXw6a
# DATA rgsGrWEM8D7WVMcAXGWaHmCwmwUg1wl/6jGPCzCNxTMNCrdQrslFh6+HnlyvkgVA+MFdKBOANu9dwFkqSA6p72w6Hioadx2NiTJp
# DATA MAuQwHWCMD9Eeyo0+NwI0MPs+2MI9fABayseTOzEeAU5acaC4+NcEuBkoTi4VIM+RyM1O7O2J0GUa+hpM4N2P+lxUUlqVa2bKUoI
# DATA lk5oRzS5n/S2/DknuGTnzT+i79XH0VAxJyE75Z7CSA2TRX2gRCZnmXX+x9bRCI7UVrfbf+x7LXBn+902CLSPvdWlGsrOHb2E1ZUl
# DATA dCzMjqrBy7U7mxeK4upzCmh8DVA7Hs+cyy//L+NGo+aJEfXnmEUxcXg3VacK5b0kiNlDdX6qEyBrl/ZKp7QdwAcJorP4505/PDyU
# DATA D25n4DuJ+1I83f4g5SRF6KjO+TLuYnNqJ6AHmJ75JvUCF6BpekR/2CXg32L2Ye8N+5B3uJQedHptvvOhBbif13jeuT8bd++t33qw
# DATA s9vcvn8f9yKa84zQrnprTcV4b6DKYUgpasttljr9ip3OZCZd7A8zLDsytpbTWwwl1OOUEX36GWg++4+yEn9A1X8juQ+u6pAFcHQy
# DATA zDKbL7w66LZ6vYwxQPWKnrbOkoMMAJ2ydi3ZwNSCGrqfK8SSGO/WOuh0MeCYsbwJlRelCbrjqb2PenQQ0RCrY9TnHdfJdZpxmzaM
# DATA 1ujPzZASzSWmp1o3htgj4YadmjgJ3SzV0GElUKq2Ux/uS1NSrKauAADm0V0ZaM8+Xd2XrsmRVAKx6Hfd1N7KvqYfFDSUeLG70STB
# DATA 5f725sbOnPXluE21PwRVvezdIIdZt8Wpgam43QE1/a456tOG0tmeZA4yOL/8Dzt5c65v8WhznP4MXjb3CtYW/IP0A4T3z9G1ZoUi
# DATA wtz4KZlIEm/EuCGqe63qEWaTXF2BYCq3Nohn5Lqcx8t4DMdXYE8v1H64FuEuxl+GbgUVEaMP+ECMvWMisk/JMQYdnIsjqV1N9z3a
# DATA vnfZDgDC/U1FrJBzFH7fag3W223+6/awjwF9W8POI3UjB3eRfedE885PmzQDfe/CurzNpPiMPGi03FRPzhHTtTUoq2vUIBsi8cHU
# DATA gbtm54mqeV3dDDgFUgvz1ZU8URbwNQNGYzK3qLPGxRuBRYDe0IHD/YJ/7GGDv8RRE0lzokfMfFJX1DDVJx8p0c3qWifzcwLZBE5l
# DATA cRvVC7eh6ufE1LPmTlGo4OTFBaP+eqF8YiuoG1kOxLf4LrOwdgUatjpq4eCGxcq2NKIFhkQJQlscLRjqezEftPgtAOrUWUsA4chc
# DATA YlndrA6sfkHnNA5vM++dpJiiGr+eWqt3eBLBZg9zZEbhrb1MmS8/Yex8crlDG7PrUsoGjdIFL5Tl+XOpysxwNMVeJjlsZOZ4IbzX
# DATA SRdnMiKSV2GALfVCP4QZ+ELdTiRrNZKpN24p1HLQ+2G3RRfAyE1TZJzTin35qbg5lNpWtC4HgRGYuUmWQCYBcejiIRAL5WvHeEn8
# DATA S+pdRNHakGLaIdsqXLEWcd3msyNS121VogVunSs8Mr0olnCEboOv3Kqof0xyJY3EyXTk3EUCzAAzr/RxeYYWQcvVcE4/GZXoJHfF
# DATA R7PSbnACS9aIxYWrgg84dh3bpnBI7oeLMWMkN26fKZ+vXc4VUxbAmHgKsiSy4iBo/K4elw1Lcm9ZYtRblcq5u5eh/fiVZ5AwgPBu
# DATA +in6xHmmb5HTkpUU1bcTmYpSbC5e8z6kmyz649AMCBjxGKk7dWKELjuD0bVPQzg5bah7L8UAxTELC1UgBQEnv2ehL8KVDDej05Rp
# DATA aSG44mgarReg3gXEavdJhGzLxfA3QkkW2Y2YWg0FZ13XfnyPT503cHp6+bE6tp5pyHaRoxchVf2JoiPBJMKFPNk/hfkkWVr9H02f
# DATA 17WyRWVuJNImVUrjtwyoQ1odaifZE3Y5V1SEqsBpWW1nmNKgI/wc/iyjSW7QcfLaWtZaMWJ5nMGGCkLM1k6X970Im5ty4AExaV7c
# DATA kHzOXfzo4VNQGhww9QnkWNF1L2fwbcPeGEoGJkOMtOBAluBfzrmsTUPnxFbqidY1aZ5M68IcEfyXiIbqPGLB2oEU9vTK7duKTUV6
# DATA /WwdouqJA8IEdSmhVO3tHMDx2tkO0OFua7jZO+rDCQcuIjX+LeCSmmhIytQ1NBu1wNemBOahSgK5R9T9V6In9UctUK6pjrRGqhtc
# DATA QvWuabGpdS3Ng7MRztgSLB1UWQNfaRd9lB8mbybLSytrly6tIF1gM+rR1eSSfh5jATBG1nFxTxLdOAZWZu0c1WN56yhLMJRBHBH8
# DATA Ra2w55DKAzpiYYsA1x0gxJ8UThAOKJxPXdAX2NDbRXEGW7Ep6TV63Bt3+73jr6dhXXlR4/mgNcyzwrY57RMW4iTz6nShBF/q/o7K
# DATA Y9Rx2uU67RwPtUxG1yg0ux+OxE2qyS2Bb0vWOq2YrQCr08TlbKwYAlmtUPZGfrG8pP7HfXz99ddvwsQkhGNPutdu/7hzqKgMiYVu
# DATA v8njYQcREzq9UR8JB+MvISL0EXRadSOrqcoWHGkTL17yqNWb5BB5ZSNZWjCZU/Qe7KtdXoK/+gffa+jhkdPM8KMUR9pRe7Thb2KM
# DATA 9OVp8dSXGToWgw7Gf008DvpyuZEse4k6hnh9IY0gVlHDOzjpvMI8qVDLm3KiYbuGX6tbautA3WPHo4yuqmmtlmKmS6i2yIDxoIcb
# DATA tRfuasQDM/k5sRtpFLSQe9HJ6ZKsBRPzmEBYEjNh6hETd3lKrwwR92IMB+oJe8P1U34pAveUj94UVJxUiWaKeiDYXMDVzEZKMMDM
# DATA 7YZz69On7ff6nR7MZ+kSKU9j0ygvbp72NnpRmsqSKR2i4gCK1NrR25g7Zbx4UVRZMYXT0E4f9IwQbyU1nbHP5UTcywiyh5yE0w+h
# DATA T7hDl/rXlpYg4Blk1JxDmhEupNn/kBLBzKfVIz6h9qQYVNHy1ai5P6cfcNyejEedLgAYf9gc563jTK9m7QjsR99yKPRycnWt6PgV
# DATA YBNqdxwddQ4hdUcCFSOTVWLWKaFYehta8v3o/VOfynwc4H6lXoWjoW8YCPgCBKmzsKkvT9X+t9h2+n/fSDaeHHbHORaGNFuwgQbD
# DATA 7BHMdNIek9eB3vs5oRWAJKoPEHIBiqXugi5XnJXFsyB9cpAicyd8nvpUYjw8UQRQwvUXewJ9e/4qWeovLy+TKWWpf3UpgktMhjsS
# DATA 7YtIzyYqM6Xj++2gCyl6hLWope6IHbDQ8GeV5OqVK6tXizNXAb/BWmal7Yqs5GM1Y6PhuAer0S7IxkUzWoOlyUrYULycnZZqA41M
# DATA BWW5viNFHyelyOu8dpSf9Q5LupyaxF5fY3gZzAd1ghk3hcFZTOoR+mNNNg7vVX+Tq6cAYhukQu+MThFwCeWNAtenGsZ+sEtoFPp0
# DATA C+kRKgfTOcB3NuTbza0NfJ4Nh/5zln46pxgzDSbpFpiVEO10WFqG0CZd/MNOtyuK1wwWmkFuoud4M9RJSAHKQxUxBkIHwSXAdZ0i
# DATA T7ropBVHTyIwWTbwH9j6isqABMdDXx3FXeKXMVxZHKogEw8ZFdO8idftTuu411db/TAnnDFdWDVFm2v56ur1tXKN88um49FR9TpE
# DATA AEBXciU+ZuoW6KjCvEr8Fo1PsC4HCU9LIr2pDVogXglxC7f64y5JVkfq4kuiMjALlPHkGKy+0XvjJA3AaRSp0KzcRk3OiV6T3mr1
# DATA 8NKhDp3uGW4scfbcMM4OYosopo7Rnm2NOYN9CW9LhtBB69TNFLfZoge8U7TrI/j1ilGy7g0a7UpiReI+BF2bpA0B1jvoA9XEz7YC
# DATA ypKvgjUkVpP3WoP8pC83BWpJVf/HvYaLf0zw2FSoUcCjJPzKyFNlRBPDfiNZTxjHQJPFaetDdV+kAxMAFDCzHolumO6xkxEVfX+s
# DATA xCVV12HWGYD7DNd32D/JUFmox1ZLttXcQchW8mGWDUhUjqx8t3Wm/qvYcH+MyOg0EsK/QwUzYEBL5mqx8fRAte5uf79C/p0shM0L
# DATA F603l+2UA9VnOsPMwoDxsV+RUL9tthldzu9ZIt1BWVcOUy1NctvjXg9loMB49m8GodSAlWICxkL18xeOnZAxRYQ6FtHfWff6SRFS
# DATA Bw1Cpv/1jKKsgxWFURm6b2yF8DPIA4wPWYy2bl2vSV0ua+9fzYkEqvds37OzlEsrqzfHT6cp+FM7E5E7gbkFCGc0mQGlaKe6coaa
# DATA YvhgT+siFZXjlNNDVy3uiuRTvZWs4hcmnxWyBW41VN9+1JugcFb/hHDNn84xfVaPE0yicPKFaWpz8jjBNJ19FshorpIaaigEYP8G
# DATA A7Omub0y99oDdU3HGxVcKMad/AT5YNI6yIHbdbPjFmZgBE97tzJLznigkWi1CDACcJiqP/GWxiJLXkvuZZCZM3+MvjzILdVlH1w8
# DATA /PvWlFPf2OVxoCRpCKNa7HWhF+u/hBD0jlH+RXRxhU2HU8MCbNfnaC9j9DnMoYcIkR/PAK6Na/D0LkJlFPhSaX3kJaah4XG3f1BK
# DATA L6Vlj2JBlwcSFsD6din3eOCIzSjBQerykn5j3D5cQOHytImcCv+N4Jh/MqnMwRniWTivL2KbZopK0Wg1YNAmw7oYIavg6IZapGFE
# DATA 9a00BQhFb+GAfzXFzEcU8ezlT1/+RJsJo3ndgcaQKNBZ2mXI3gTggLy7eLBYeham3s7Bs8j4FMR47BTujaZbh02jwX+WP1O5gpKl
# DATA cFQekthdwr90aCzn1qjhieLYB3VYIMgq0W+cPUMyHdylYOMwGKoABAXlSqc/zqFf4rHiZKBWOQt2FGUCB38FW7P0SaD3cR0xvZvT
# DATA 9Y5TjnNCCvrFXVaPyDDpKu0wIblXlsBuIqULYP+1aHF1bYIXCqhy+kb3TkJEx9V8D+HhCAiO8ugp9vpH8hoFy/evmbFqmDi1e34L
# DATA j8KuysnAaCoMTEWEqEX1bvHJsIXgN5HHVZ33YUJ3Qr1qND+UcBAJ92Dca3cBl2xu10jZq9dmk/4iqERoSgtn9J+8aXmuJ+ULghEn
# DATA cfaFThz5jPKmiFMKXDjQlwAm1JXzvnyKiMJQzY/xmV4GgcMHwHdY0TNwSrO5YRnF+JmLY+50ME5geocyKQk+rHYN/NUkEvXKkXg8
# DATA dar+Za6MMc7c/MKAr6tBIxozpGQn/suHkSRCk1Cln6OATaDUMnUXXCtRH6fkNJRIOpCnTiimwVU5GfQfw72vn+cQoASi1WFrSGaJ
# DATA XvZYVEaXBOF0mWyND7pKBEOR5/FJX7Wgr5vadNjqnSWse4Gog5rQ6FAtHYLLFACuIPoCLjISrhQsUKq3wkRwrggXCPkZR+mIBjGt
# DATA ToPdqzE6q46aTfyTfedBdwFZGzKZw15onTHeFbVcavpRNwjtVeDX/eb27fv37nwn+Yh+acndPLh3/+37d+7c/8AlyVGM+Rq1qW3S
# DATA S0ToK1HEl6TTkl+SvgN1vk1101e35xIfOgywWw9ukn9WeBAbzAfd/tkpRQRinRzKN+Uue9oafogX/3RbV5z8z49/iYKIzlNrffph
# DATA r2lxTW2whz0GF2H4Dx0fam98IotYsdOsySbmmpRNvkyZrEw3RY4w7mpQ/B/dGsUZ6eM0w2vtXIaSEDzwmRZRa+h/R+cwTi6Bzhai
# DATA POW1VptwMWiD2E0kTNOUPdKu2yIWskDkJecdg6nEsnmErca+ZPRQyN+AflW4+IqyvvxndD2D1Sbk6B+SC1oYCgqF/4eiAMBP/bG+
# DATA 3YjTRX8n2/eTuSD4ACcDYS+6unp0aS9N8OuAIcluaHCG/f1Yreo4cLONvoCE5p8hqqwNOJzeGLExM6HlfSd7k3kuwplxPi+DLSSR
# DATA oV9wn0HJndRRn6PaigdcNfvo+Q0PWxkPIlgvfUuM54uusRVFtA4zgB/iDma/RAAoFidbLdGAznhKqlJ/xCRTH5PCR6O4PQ3bBbS3
# DATA 54qB50m12wrQRNjV/U+q4K9BSlCN8yc4lkpi/SURsRw6h7jlEByKkG8cQvQMyelzSv2rk/6+qIUNpkSLFofYfIMp7LlSSjHz1FI0
# DATA +SvCntC4WuVwLP8nosR/jgDGP/XiD9ALVlUZVkiAQmFt0MnnRJZ+LIMizrCeYXasrjtwf4gPmnYrVIG+toft6KZTDxNSH+uI82SA
# DATA MVZoa2ReD1trrFa0alE74ht/PxLLZRG5KhEIO4NcVh208vxxf9iujZ4goJnA2KloOJwKIdhUeBYrfJmDPwCIxo37cpkb+fyEV0Sz
# DATA O7RboxuqHTBJrEcEPZDQxfIGG+3LbkQ1cHTdMF1fCxUpXlKlDDRxnd5xg01oZccNFRmzr1uhzACoZ1C3A5nUFDb425t3NnZghgNh
# DATA 1w5XHC4R6wga3dFM7Q6ZjLU8G+6xYhqFdVLiAHr3lHDS0V/2ob6Id3rt7MmMM+flTyvAdX6UWJd0w7YQND3GyNN0X+YjYxpG8iTE
# DATA Ag066FiE1DWjbd1x7YYDd2pbC2Rf8JQJGA0KX4srjLYW2hdm8T3LITaTURwOKi7oE+/KhFMFDN3pCa2ircIR64pgadReV/P8FGE2
# DATA nzqymyUKFGYK6i27i1yYlg2PU32WY80kjDmI/LYNkXNGn+cUgL/vy2Gze1csE4UTCtPxry4VwZE290wwmJ2nhjtGz25vcJId3i3w
# DATA OkIOcpzN6vGv6HhGmv/HCOBqnQWZ42wumphOFwLZ1ZuYoIF5icMnkKCJCK1QY57EZ3c672ArrgVn52IAlqSO5hpfanXK3r366op7
# DATA sszcw2FMFq1/dDvzAhNFjHsaIKGdzqpUEEAwjgss9zz0Hl9WovRYnXNtdTvqwk0uhihAThdRdpUy3J9Ig+WfFZ9wko2PUTuFQ0vw
# DATA o+c6vc+XL0KZUbfyrbDGNxfJqMXYntVLiyxGA51igI8rW0ZTCn35ogLaKKO7o69efPk70uzTrel5VCsXdhYEIZ6Pf59DHiVcWqZ+
# DATA fYmfJnhS7kxE9DDT/pQagan8NZf8g4lDdfJchGLur8SF4znfYJ6pvv0Wc57AwCltCF8h8CZiZ4kvhNqGr8R+rd2Mau+UmKDBB17+
# DATA qGYz7CIfALWhkVNEmi2WYTSviEsvSJhWeiFVDmJi8q5Fh+0hOose49+1dU5GvYVvjCZI7dhGs6lk8GazLL6EK3pT568upf1BNtRh
# DATA RocnfdCLNBhAEUCQURYGZWGfQeFHw1Yvh/yMiOEHMk6VxW38Rv5NCH+QRhkCCXSu1NYQxWp0GalywHpVQkwRCDEiKMHfxwRDTMwt
# DATA xXQb+UmVthInXe0cnYkHDssCHL/gIYOgB8+589S18eBYJ+sD7M/OqCoyvUKCEtCqi0caRLkqMkqCsUp4TWCDrDr1HmtXLOljMWRX
# DATA HlMTTTc0VOUOyMkqeM2dj7/U46C3zmSMAELQrKUFxbHrrpMlkopRO0NEqaxa1fG6N4oK6IDKwgLaBWlqM/bOKMnZk8WL27AH0dRW
# DATA DE5bcWdPESCx8D0tfPF7JizKkjO1LwACn0+pacgOThAEOTzOG6BUnzo2RWnTOkbhqXY1CkuKPV11orULytt9w9ayRjqjp0iF6rMq
# DATA 4q+oD1toVWukSNRNSqw5tUnEie3/+XUAvmT1lFBlLNkVpV/bF0O0ZeZshTNgmAowE9yNqd8xWGbwKWWRm9YscUp3SQrb8qvHbEPT
# DATA mUKEVc+5+M6ntNvm66Ur0QZdXl6aufXxULOrrPMKpjprrrO+9Hb22l5opiGhS/FbnYa8LD3luSz+A6VFCmX4VTNygIVbJAZf4PSA
# DATA HxFSpxdLbFA+vGSw4jMdGsxWKXwIsIEQK4c5XsueSkh8ZoxYPqgvNrUJXQa41jBHsAZK8sOdYxlbGY+EWZJFbIl2S/hzlL1Emph1
# DATA U+dTlwIs3V1KKQLKmBTkqUDAlMMh1GQ0lGud9HPw2dIAvPFFFEKcXURwjiZnZnxT8hdzepV81NfdedBGRr+uShKs+Rw9FqJGPSSt
# DATA oEYfiT4OMuN3zV9vYcqChM2gIgM8h/mQuBDvy4JOKVawfueOi9DlmBF1Fi+8kBL+hnw9sIBj6ATvJPTWEwfbBaaM+mtzaXL/o/k4
# DATA nJh+pxMG7tmOIgqOTxnI2gDBhSnIYHTTRtkmDDXGRZhvNsHBIZbZbE5u4C6iM3e8J88URWDkBZei3dXrp9OJU9477PTSgya8zCge
# DATA omaRKqbW518OLkTsDKJRBL/F0llTSRv0PT8oM7P1ujjn1Ioi2vsTOjB9mLELjzhTIkEZF2QaU69O4vrNxWQkhy7mDvsii+jeFUVy
# DATA x1w1NmryiyYfyXnsEAy5Jv7gT+zpODuFja1JL7dhF/yAaL1UnmdQsbu5oNFCSO+pQ7R0eLGDx7uCy70CL5r8wjmRpyxq0RxP74R/
# DATA 65c2HbouON24CB+IXM99HqM9P4o2sGQJJHYhmgdXNx/l4RNuzni0Mjoiaa0rnrXI8hn7mY25cT9lUgzTn9mO4G22HGFgfO9sxghI
# DATA Ako7LCNwWp82tEoyawSeGy65Ind6g/HIQa9Bv5+6NXnC5Y9cYOuOtyG+jMuUFJdmmesU7ouRGCKbVBGZTVMTOamtsdRcFDTXlp3a
# DATA HO/e+cjVv3LM2qaFSq1w31IHnHwbWFR0AxejIrYg92uGVR0QBGdMlKvBFGuBz5v0/EIsxShs69OoR5cqzZIWRIabKBvVKQWAuGeM
# DATA NdCSTu8hl25y6Wk9DXkI/uAvZ3TLarV9KawCeRYQDUkXiZHmRWeQ05n5fTbHNf7Uh7Wm/CDTzFTeEL0lR27vN+IJYOACpAZ+I+7+
# DATA BrK/seGJZiWi9f58l+XCY9HYFqaSCO1cVaw0bWcauZdyGNEPAncP5xYUUTPoJVRc1f1bhrHohHmF4k06XSxfpAPanjFnH3QO2K+6
# DATA GzPXymlr5pIZ5jmHzmBm0yj0Q5PFjs4UhWlSkxh5RaQYmtoHTmhl12CWwNY5xcy3+ZnFA1B/18iHqwf3h9KSyODQRP7abIo9xhG9
# DATA 5aBOk/TIxQRdpDxtUxwMRFDNPNDIEAz9GTpSYhrdMFbOdKTG7gf4ozSo6Ex/DrGZz2xXKTTVRfa5Id6bELQrV3x2qMo4vn74o0l8
# DATA sRSyAzf7lGHFsfxRVpVvYftnkAjZQMPTRbNlfF+a67g1aevkUTKVvVGONTEep2ARC4gkLY68kM24+esrBItqGu315bvI5EYXQj50
# DATA sn75+t8/54Ryq9gAoLUtCEGmxHAzqpnjFL7xamegtpc7AnOQ1icQPuYWS7QS0di/qpgfJQ3U2F/+yvpMo6MkZ88Gx8gX0/MwBKDi
# DATA hj/Muqmk9UDrySlDY8wjKCtzjDofRJOL6q+AtOqU5dxy/7AUbUGTybEJ3rsl+aoc09jWk85AzTBYA2qdgZFqjYYHSK1zOJLIBUWT
# DATA hGioC37wSaDm1lXvF4Ad44cVTPsS5nopCkPxhQu1Px6RtvsR3LIpNGUakjXVIEJYiq9y6PVxARuUl29R28LqnsInJZNhXfDQSbhk
# DATA bDuX6DzRjIFcbj2QoEUls6XhhQXVbhNJqdnE4TebQKTNJk+AEztGPkELArIpBAUC7CbE9KlPEzr0Hv/Xlz9Rm/fXFH9R4GA2MxoB
# DATA m1P8BRMygzhDgAcCcgkBjHbO8lF2ukHJ0OUgSu8DVWDvK8l72Rn/BVDl/Of9Hf4D0WL+euf+vdsIB4VPyzIuchNVM5j6qdM77I7b
# DATA Go0P8znl9aSH6A84/mSYfY/AbygeDENDx91uAg3UvubpqyVf/puNGn35KUHHMJSHCV6puGgyP6WoW8GXKY7FTXr28qeAenah1fhv
# DATA //W//6T/U4zooAvCheI0tcHZ19IGYFtcXVvDf9X//H+Xrq6umr/x+fLy0vLaf0uW/hITMIYwGNX8f9L1f/3114HXqAOEDPA6QBcD
# DATA YnV+PdJLdgD6c5h1s1YOYGUUB75cW6m9sVJbWNg9AU97WRBTZSajE3WUIigkh3EhlG/nGNKKnGTdAUaLnQCHBbhR9bY/Pj5ZwELm
# DATA zpXs3tqqEhbyUdYCrDE0fkMku+0jKJbh6UnrUaZ6l0H8B9ia2zXVt2yIQfJtJXUcgLQBeHm9vnEgOJTnKAIvP8kOx4TfAfh3IHQT
# DATA FukC4GHPOrUDFpvuzhrPiTq3ZafTvxBTdqLoDr+X/wfs/2tXryz7+39lafW/9v9f4n/pOM/4DpLeWFhQGyEfJefJ1rCTn7ZudTuo
# DATA k6BfyQTDjnBbl9JvD/Dh4iGWScs3+NvvPR7JYiCxPc4OyApTNi3s3Lq/hQnO7mMyTcRj/rustEfJyXLcOXWN6u97bed1gG5U8juH
# DATA TuicZkHkCr/P6+xRXlwAbkOqmn3o4dG4RwA7w2ycw+lYGvYflzkVm0793X+c/NVfwT81zlTnIBrIhjA2JVWlraoLPsueDNQErY/w
# DATA 0x6InR99lDgv3sRsvLfhVlMuB9/nh+relNcUXz0GiABVCc2pfvLRR861Za5vLifLelRclIXo3I0vq1MeHKdTXBOI12cl/DppvBmt
# DATA Cn+X1UxPFhZagIGRmBlXN+lHHbiulYi6KphQRqdj1WsAis3XFr+7t1R9o1U92j+/Pqmav9cm1TXzY1W9uP5G62DfeaL/Xl6ZfHOx
# DATA NsryUQlagfmHrCti4iDbSf9IJ4N9jRSBkH4lhcL0WM/dt5LVlTKgACvKgHVjiNbNHuo29DlFB4z6rq02TacFmeFuaExMRTecZ3wq
# DATA Jcny2v8ULp7g5pfQtNVag84u7Li8Bsh1D3qd74/V1Th5DOdgXW1vHO8kmXDji4vJdpaPVduY7DBp4YFdxWurRs6raHcaaA5p9Exn
# DATA W4P8ETCcPiCODrNH/UM+R4+SYef4ZJTXzLKZDisye83sL/20rFcYJ9+fSnbdS5CXJIcnrd5x1r6hDbooDZi8TQ4sAnnU01ApUVBX
# DATA LSfU3rAzqBa0YAoRER2mD3hRXfSQaBPWrJLoXVu3mxb+U+v1H5cgtmd5KbmUrF69ov57/eoannPgDYtbo57s1Wo12kAcVueszS6I
# DATA UP1uOzkettRw6Ap72B+qkQ/6kP8EchEDVuJYiU1qHRAd3GAq1tTagkiha+tTEuUWUE/r0EArIn60s8ggg3WQTke01DhGFoNiC6r/
# DATA not5iHmklSiYfa3XIdo9hzmfVHAlznn2xORNJs4yM7NWR1INJM7SOS+ZOvOGsGx1ZLyATNSF0ML1rU0RZdZpqcW8C5aZo26/P0QG
# DATA SqTQXseUTYDzjYmyl3ExzYeqOwUc/q3kHHApW6DprwOQezZJFEGpgkFL+uOwoUk5mVSECywwoYra063ucV9t2JNTNZJ3d8D3BGlo
# DATA CpN9uz/cJLYUZbcVm9dect7god5Qh91W5zS/ISHKVbfoKSD9qlUg/wZbhW3q3HQftgMPYF8NQG2FQ4CJU1UtXkrWk3bn6IgQkNH2
# DATA gEi3iuV8qCjeslVI2JQrNgZ7UZNwLbm0mEwc6xj3TZEu/YVGeDrLgRbgBR8B/B75ZkOeA+IExP31VZ5KolFnv1j+P3XnSNavOT/U
# DATA VZejMTtGzosj+JRNuq3gcBb1mDPa1jYJd+KM8x2plTqA4mON0qxiVrX2WC2NYtIasrs1PH5EOaobgPCv54fmhWoHuES1b5QYcu4S
# DATA ZWQm+yRZAt7+GFJElEjmfatGVb1PWuS3aiTuvlXLB12419VSQKlO3noLkn692UiuwR4P1OdKih2MIM8z0GPJyMaIr9UaDBbRPEFD
# DATA zBe1YM0fVQfHablGvdk6LpfOoz6hahA9AhjcQcKsm3lSB2Ht9vru+s31nY3mg+07FXXDf1JPVioz6tkl0O67na6SjeuK9TSXAGq5
# DATA 0+5m3qtVehXUNwGulB+eZKctGrlqvVTUrXItzwANeKs1bCmSIkgD/FYtrZreFGNpD4GnuS0BB4UkYIralTQQgRrBpuV9psRrLUlV
# DATA 8xgXuM2XQG6zc5ISeDrAZjp/R4IOiEggihB7S+S40nBDlEv8bBojlvNkHRZ2HtzcubW9ubW7ef9ec/f+exv3mg8ebN52i69vbbFT
# DATA QyVIijCluu2NB6rLWKlVFtdAoiiRxKX2kZfNgewa9JbDl8WnOKV6A+I2U9y1ltFUFsEef/k7eIQYiuBvYHAofiyQZ9D4+Blmc7bI
# DATA DgFKRVzD/osvf4n2yzg+o48pVMOYKz13TzqjW+gQkCyrY0mMlLH6eKzMiL+Jzna4nUp026EdDkd7n9KQnVsSqMSooaLvyZMbC38B
# DATA /U/T7v6vVBU8Xf+zfOXqmq//XV259l/6n7+U/ncL5Si79tojGDPBgJpV7Vu8UQTqE+eWlbXVDQzTBbLFDDjl1TX9CxRB+u9+voBY
# DATA 7eD31O0caBMbeFzoIsNM/wWmUvO3Sdmhn4yy0wHc76jC8VAdSQcU8qhrBfcWOKwXTNUUwcBAC+R+hp6/6J1NGtyj9jwAoBrv0/6+
# DATA d/PO/VvvlW0GRMD5bFP6wzZE33PaK8qBKGy0hJiOqKCAl07vvWRKAhUQCtV2mps72xvvlCTmtgPCrTONQgqdWE4Za3gtpZv33l+/
# DATA s3mbTxVAqnBRqDwwWgIf0w2BWMyg9+dLOFXqAM/U01J5EkUFX7p2rTyrR7YnzbtwWt3caG5tb76/vrvhQNfj0cQTalMGXfFTBhnn
# DATA wgXH6Z1WHv/rZKzCJ0wi0cJOKhjhXoFv0a0Dl6JrPggXYsYi6JwXRK61wJWSO63JmHyTCGRX3/2NP1Bhd21J3WMKKeR8DDwC/RsG
# DATA sbK0dh3Ddh8+xPRHsiwEUPaH7dJhGfRhq/CIfyopfXnlGkUOyq/K80wHRfaiNIWl2YtGJsfC4D7uCNwIMKY4dCLRk0noST6EE94o
# DATA fQQ2ma2GZ7N0fukSO3LoiFOM/gijiifBzrXV6dzpF09XE58txXnW7+i5urf+/vrmnfWbzjbWwc0UMCtbvUdvdrIRKHBy2f49LyLa
# DATA r80A+SN7kICNpjkYOjxjFlFKT/o5KuQPhp02hvGnPXCtLDso/dgGKUT93qqn5LAL6SVgV0OibH+mdf9iWW7SvfXq37aqfweo8/bP
# DATA Zq26r/iXItRJSoq9C006R50XTL4lzySFQOz6IiKzG4xIA8rJJIoOafqHdP4zk8ELBPL+1v1tdGEmAAbjmCq9sET75k/IcoL9kPuY
# DATA gmMxVpz7qF9hXeo8VVXoU9WyBr0N1Zsa3tzkeqvKEMgHQ9MNm4GiQAo4B+oZ/Na6Of1bY3nq398fZ5S5CH4cDVvHKHyYwurINa0i
# DATA hjW1hi/h8Fe8YelVWI47sNcaeiwmCpupbVrd7+7ubu1wzdsb//uDze2N26lz6hid7dCSdUVXrTj91vb9mxvAxpSYRXoLneJZXSbW
# DATA x6OT/pDvpPUkvaku1IrNIHibf/37YP39jeb61iadNOp6gc7i0VJmJhgw9AMADDUUTIop7sVe+jdVdXt53Bq2szb8hS5xqdpPtSX1
# DATA /5bTG/GSW8O+4tb7iZlVuC15WksgdRTQoD0ae+sAVxRv6Ovw9y0CF+tCpHnFZGbMSYMKcAV0QcPvavhfKHcdtKrqRq5VQ6xaQ+V6
# DATA nhn92lEGjGPGHDHAs2KfPFCAmydv7nqKV19FlKCLbnXr1A36QVo4NGzphmv9D7U9iemH4mNah9AB0iuA2hWEvMYSwJOMex/mjb19
# DATA eAFsmLpdouHgW7TI6OoP+u0zNZnw+eUGvmZT1o3OUQmevrl2CTPQwH/K586k3Yj0S1esejahvtQGkDL05hgUtjWQz0v4XF2GJ2aa
# DATA 0fWugR53lJeai6u3h0oOporKtVGf9FoozSlhzk4X+cF+9JHW1OLv1xqNtI+WZbTUUaGaWVKvtHkhPotOvRjigtmzbhXqxURj9yfn
# DATA h121BzXxIT3C2CcLJSTuUrnxpiFmbexu0LIhZ19sDTqLZAxfNMbw8g018BL3Xz/Vbq4wAlZNlyMDMDgxN3SzbAAPWy0ylYtvVfV5
# DATA Y304bJ3VOjn+y2gEefktbVjnf2v8r/pWdf419yOopxzrrmxSfQbl9pb23yKN+Nw9XkwvY5hm9mB785YOtNCVsXZdMZxyqWxUVmpd
# DATA fH2V0CWRv6eAdjFo4k8BPNBop6DU5+TWSfDwv6WnUc0UHg6VRJVBQELIiEJ5mEgXZhtA3HSJ0Irpnjzdl5oyX23VWL4BXAb9l/DK
# DATA oAocZCWO8rD3AL7A8KGj+AqFYVe0gxWLRMU3qPCSwW3IGwY+mnZYbq2/s9HcvAv/DeUpvFrrq39tN4OLfWt4dluHzZQIYATSw+pM
# DATA hkgROOQqXcGP+l3FoJ2MBjp8i16VOSxcq8Qg4sx2mAUzUoEi4HwaOQ8aUnwiHWnk/MVSjho1JrKXeCWcxE+vIrgHCUnQFhapvPgu
# DATA Qtd/X8rmP4XoTwW5bpu7M5bsCInLZiDdR3it7BATOEO0X5WB39HlvPeobChzD6rc11B/UBz+i6KShxETRCUQrEU/RxWCMxJ1oVEL
# DATA OyyZgdjbSnm+zjO6fLVKwJnV6kDdPvCqkzGwpgTAo14UA34UzQE+VwuKBJbaSeAtF50L7Xdv3OqlA77Iirtj/vQd7Yu2LFD9+q1b
# DATA Gzs7zbfVjgXxlrIy4j2d2A7oCS1qDeZGKWI+3KJiWdt01qrvFT/O2qBjfwQ3ej0npH28keQnrSF5fySUIEZxoDOR9Ra4n3DqpxRZ
# DATA cINYsLkx43BSnHPOhY/iwAElfMc2f1oXI0sj+14VwAFPFnSuF6jLdgpYDub5yks6uoy6IdGT8VseN0FYaeyLaEX90QnA4RfU42a8
# DATA 4rt8JcGPbFIdOTE1qAmyEehL/msmjaqeKweQA3vB4HgEX3Ke4lKpyTifTPQJQgOqe2lL91IJTQMXhvNLlzQr1pgE8q7MmSp1Kh/z
# DATA KWgaLl2i5ZtELsti6iyynayY4DrOU3SYUl3XBJ3C2NVv+GdSSQKyqTDN2KPSvzeqZ7LX/L5JKeNmb0F1Xmo9xF0Ib35wb+fBFqgH
# DATA zF0z1ARBniQJFGZA8CoOAh7GDsaUPRULxK0/lWQRBp9RMiQ4Gkh6ppGCVgc1hXr7I1ytPcAB0dXR8kCHpJ7JHEqiRf1yD0LidMv2
# DATA sKLnTgdea3j8Z87pvnX/3tt3Nm/tRqZZzi5G/Z2rs20Eio6uohXKkk3N1/U3Yt5bo1ELuBdAUoSUgSjnqU436OYnFvOgK+EpcEem
# DATA X4b9nEwL6hMdAwfaEtSMFz31bV7au2TbhEkul4PdbIaAoXNc2nEYQbgb4g/7TpYzZPglfFPRPoAcRVlfcLmXIU5KWMWUKXiLWgtI
# DATA YIn2qtrB1TW2HOB3eylFOkAqM8+iQPj95H2ISjP+gHjCfoGsSH2CNiv6A9zb+0F1nDH1L+b/zxGyX3kY0HT778rK2rU1z/67svZf
# DATA /v9/MfvvzlnvUN29e2AshOAU8rRxPY/7w85xB5PZtmRWGXLBs9D3KF+hwIe5fJ6MhHWXn3BWUm2MPTrsjbr6B0Aqqi/0TxM5/ZXa
# DATA kOHC/yrW4vc2vgMKyp0HN5tbD24qRt+8ff/u+ua9dGF9Z2fznXt3N+7tYuQDCiKQGmaYfrf0Vp3cPfaSh6P9y+W3gs/xxaVG7dI3
# DATA U+Bjtbtg0TvstvI8uY3bkY4ae+qYpABqXogh9vrDU3BGYo5VaOvjw1dew4k1spWPvk7eTK4sr5BfJTtlQYreh/nDh//bW994+GRp
# DATA qfrwyfLRwyfXjvZTZmGBFU92PaWBNlm1zsejZ0ZgHi3sEfQkNEaIGPJCpfyctgQGTiFzAVxRKsna2mrUPHHxAcKXNEJTSY30UKW0
# DATA 0+61UnOelGtdSNXKpmnndu6AB/CfJajOiaC2xCGwaIA+wmN73t6DSgBoAtsCq+8VtOamtVRPGI5PPYJ/1cDalEkMXCIhKyBmQ7Z/
# DATA ocHPywQGKuput+TlglY7ZumJ9oa9/BH8pfZNCrBPw1GZrxJD0wPhiBnUjlgkYQt7bPdTLfGfaPW7ujzRb8pvzdXeK1A95/PUtqq9
# DATA enV5X5MxJXfTE4mWK6R+/U6vS1e7qsCyrC3RstRSfbmC33QFtHnCnPEv8sDXq3+rBltr/n11/7J6tOg/K1+iaYcUbhcfKQtwSCVk
# DATA FBEON9qlZkBBI47cJlOeYuOSm0VSmvLd0qKzACOAJ/P0Wd2O1t+GK/vuu2lk+30VbkC8RwGk5l5/9Dag2XhbFbxreCbqMQdW4+Rg
# DATA xvK1+heVLu5gtLSyllyif8TbHsBNwWosh0mMbamL+w6trEQvZvOtL2ZbbI1avs+QGMLlZLksNxsUL7vDfDXa4vWE+tRm+LYnEcHm
# DATA 6IL+kDxT3O2gfVVqJuAZGOuH6QxvtQ+2NVHe2t5Y351FsRV95yiir9blAvqKuKUVEpshpT9vFQM1NsqSEENz+CG3WeFnMLbmxt+o
# DATA 4Yrf924GKtGb8G2nd7x539uiBf17sHV7fXejefPBznccTaf+5KyTddvM93i15dpqrySENQGXpLyExDjVMcmQJuHe2KRnmAOHwNRJ
# DATA V4Iw87ZQQT644mm/d3+3eXf93vo7RnVk9IVTEn5Ldm1Tygc8275yGLdtwSkTh6+7CMWA/IX5wmPQl7QaiKElyrjwYguSPUoFE1TM
# DATA eEpa6lhOvtVA1oEvy/Br+WqReOLVxQI6HN4RwYUOaHRUWq4sr1w3jkqu5xU2G2tQNMbjLeo6v8bOX39FetFJ2s/tsupcf3USBMIX
# DATA QixA6L/JggXPw7omNts7dpGyMmJnpfiLbFNWT2X8Q8CII1MYi0HnFxsVD4XApCItKQ96nRhI0fQ5vHX/7tb9HU9tG+Es4e0umu++
# DATA HFX3XbB5Kw7Bcu7BZIG+Do8xd4rsS/q94JsSDHFGs1VELS84IiRx32aJJw6VixkUvRSXTtZ6dAsSmSv0C7KV7u3HmnK8ZrmeKI6a
# DATA 39Ke+eHWC5NCKCDofhfkeZd1Rei5hN/uEfj4vqfuxXda3Y3XCHwSWnloTXUT+3pH6AeOIET56ZUktLryavxAC0AW3pK5J08mU5G2
# DATA FKo+4G2fNptRa+DO7eQeOJsvLCPXxPlH3bRV0mBgJBp30XPGU+qWnQOMKyluRcPwccE9dZ8DrxK+JTYUN1su7y3vO87nGmdvrw6X
# DATA P/BUfF2Vez19XdDR98d9FA2o4JLMVtPWj3EgJSxZ0SIradc7XfMplFcCbd10gV2lIVpxidUrqWQr8O5bCV4rS1iTvkbCD5k0PP1G
# DATA Wp6bsbiXQzlz1M3lump3P6Kw0MVAGYWTqs5B1KV9QyufMKIR3zWWyzj5Yq6lkxaTlU5AUppFhtbTBXtgyZH2THh07bvrG9KoNoRW
# DATA mIYLTRIi37u+HGmPqmAHh/2jC4vOj+u0zkeZra9G9sgAFXg6w6Y7JeRdF071MQPsFH4u/Epc02zY0lEC2ldUQEOb9aibhJ4HKrOn
# DATA vti3nkoyMZBzvuuvfCXqwgWPdSZF3RhpE1GvwZLzcYb6QNZx1zgjRHkhThecZtohD9EaVafBEUzeCa1gBMSJgxR0tZhzzGsTyaNG
# DATA VRA/0BxVQ14SXzhITzt5jv4+zmY6T3GwSoTjQauLCoUuqkfcs5PsiW5AJyyl8p32RO9Da3fgsBXC9GhgCAAjacFNiO8aeHGytwV7
# DATA Rw0vzc5dpWB3c1iBuZLZ3CuEbNa4AKOQ/JMGEe59MYHUQqBzkcIcViLM1Xk24od4TdJLgE5SA4Q82dZrMIlpW+jbvbD0PlRHHdqz
# DATA 67g/v8T47vq9dzZijN3uKN049Zkyg3nPQupzxN3Tfhtw5dpW/n9ldjqNlXrpDFmcXShyjJnCHF9RqhWd1V9HCWmmpHshJu2LwtN4
# DATA cYwf67tjgUhd3PXik7J4LLVBf1BSzfuhQoHUHPX2C+vDg0LLIYXlTTY83wGJKgm+Y58CvDC2x6eD3Li8Zb0cnIla+WGnQ4rvCuam
# DATA 740aKzoL+Bxui9wAMnOY/4M0DRwUYgcp7oHX3JsESS9G0BOiMtv/oLGCZSykPu6grGx8gEE5WFuw9rTrveJAZmpKGsbwx18vTKMk
# DATA w0deaUDcb/jHhOGASy4vjfon6FRs1cCNC6owJ/JrdGMOG9W8zdydne/8G78uPc/BYrKIaYUiPcgXWT+o7pCxtCJVGBiYydE5fq1U
# DATA htPc6QjV42ru6Nmfp9LleikDBKiIG0v9awA7QlkvctIIFTjW2Fxep61e5wikEM7yZT0M95zuRRN36aRM+BA25hNcek4LhmkkpR4k
# DATA em55frw2GZgniYmKylJkmquRSSCwY28r5pjLeuNTBDstaaKxU7fvZSEboQu0UHyE2nXbQMkeuuV4QxGRVZBPzASIKwt0JMYd36AX
# DATA kUVEowXzWdBGnLJKcZpg8HOuPdAoLEyv3U7m7C95qXTmOVdvqY0YrTzbwD8hDjBYQ00dQ3BDz5XczHVedKkIlUlwrnqRrODN/PSD
# DATA Hm254x6p+hcufrDH5nbuxbHGVcFUzTXgknNf+P8Harrj/3faOWZ8v6/UBXC6/9/q8uq1Kz7+y/LKlf/y//tL/O8bry2O8+HiQae3
# DATA CEETg7PRSb+3ClFi9wejqmITnM8WQkdbPQuXGeCSOtCRgMXpeQWyO11rePz/tvfuzY1c171o/uanaI2s08AMAD7mIRkyInNIaMR4
# DATA hmRIjmQFRFAg0CRhgQCCBmaGpnjLkpIbp+yy66TuH7dOVZLKvafO32NZskaSJX8F8hudvR772bsbTQ6lODmErSHQj/1ce+211+O3
# DATA 0N9uTnkFjo7JGw80GbBypSee/E2BvD+H0+BLuwEm4GMgq4NEkgEvv9l+gaYX4dylk3d5oWi6EQ2p2NF0jD9xun57T7C9JBLCCgMg
# DATA a1XaQ3zSivkyrbZUkLIaVyhgSZ4KZSqbCnhli4lsiVcJaEEClsHd3MUYr+qz8IxXZaiEfjVhSzZ10Bzfb3SxBkH/FhjJYXuMeCRL
# DATA Co8Er5iQJOIC7Ik6ZZs80sou2yfcdHuAQm8wswRZCYK4O65tdzYeBdddTK9cGpxyTjKdSMnqxHAabLco2UOvbMJsABK/aDClCZuu
# DATA Z4yKtPt0DGVazVCrcZNqKtEZd7bGf0u+mDtlnK+xOg6DqR6LlVmDVWieYIoSJ0eG07T7PSEmxXqhuUFnMUdUYuDlpcFS6LKKpZXh
# DATA FC+1nKUWFpMwoa5a+o9SQiYZ7aDPOjcLsjeMGEKdl8ZOiIVynlhd3waQFeORJB5OFhZLaXbP3mGnWM68qKFkL8Af6K2mOv1L1TKl
# DATA pSOndcsp2jrVXIULciroyYkDenL6/YKe5HAkpGsF3fSS7azMRFXSrtJgErxz57bT4Zr2u8ahemOhmG49UVmdUrgFzR/l/JsMKUtz
# DATA Af81SAoUZk/ECACjtldricO4s3FzSt77WAu1nMMdajYh2UvEF/CJRKlYpwyaSLFUa+MQR1zUghOrPtE4jE6jdc3BbjLMloMPRI1v
# DATA b22s77Tq66vyGpt4n2A7IcX9qduiAVeZaJOykYFI1zKiBNH+cHk2OOcEHcYRj/clOCqgzQvJDIPyC1Y7qZpXg1VkGRITLWbfr3Zn
# DATA PIzjADMUqGBvFcI2GSLgeQd9KzGPJRf2M4Dhh1vyFY61JQwCcZ2CYPYiEHzJl7NL+Ojto73ewXQ4jTkul6NoY/ZkhrekhtIcDAiQ
# DATA xxv4vHGtxvRIAe/+wzFD8heMWPyCUc6F5yztg+1DamqQE4O7sXKcsdxUyWaiG+WZN5+VRQUe6wUvaVmNbsbC2vejEtiu16oXzEPd
# DATA njD38ceEJtTfepWJ6VLIV6oSYF0AmvUkHbvLy7rVwrT6yJ6lEk49TnDK2GCVNbJJE95/C9IAWH73YrVM+xOtBIwjAlYUzdRGao1e
# DATA R2Y0rsVMNgi4oDkEmzXMxmhJnT9GMG1V1PDpAA1+WGRlzA9VyaVmoUk5MQ8740pvON8fTsCPel6HCyfgYCwnF2MQiJShrhkzO46E
# DATA ANLjc5TdqHlqVHlRef5U7b6gJk29rkSEZCOtkOfk7dPZ1AeF598/0W1M/3D1zHqKZ9L9JDoCBzXfGdaJIC8kwAckHoE8N6oLKnCe
# DATA AsmhjqRxWN6BiYQaeHiBgF03Q1Cddru4KTqrDIhfqlWhNMvjgb0x6CmMZq71Bf/ptrHiquxRRvOLygucoEIg2FiI3ZATFKWRmoG7
# DATA IX66a1JcKjRuGi81yRBWo9jxTnsEWcRaw+lkNJUXJ4Q7VVt8Y0ExTe4ndQsUoXqAjDSsHONP4q91poCqDVsb0LDMwRSEIzxFMkYm
# DATA fJ2i/MtAKPFkSD8RDkWCoSDEyynYXRg6xfA2pcQz6PuFraZMlhjvZADxRO2YgPsLdsKjEPK7TTuHgXFigOSZ5784+xRwkoKzb88/
# DATA Pv8IM25Cgs5Pzz+B/JnB2acy+2boQM2DC/0HA8Eqgv1+G3vMCE4fYdZjljr4ZQn9hMBMn2G1fzh7AfBNVIuTtDNZF2QKAfebIcCe
# DATA DHpRFys04KGCsy/E+3/CVKD/BCDmyTJW2gOGGAUQIynjcEO77egIzWMhX0A4KxN/6nNfmcwj2uzqZKh68P2vME30LzBJ6ceAdiVG
# DATA xp8bVdzwDHTRmVlFjWiXBWKkDIVE/2TIIAoQZEm31HG4N5BEJC8BoTEclwm+JQfgRVpTfxOYpHP2PHTzqcoDRTIjb2E/PPsflC1b
# DATA DMdnZ89lbYUTteROi0wuXyDCFzTsl5hV+zkA45eoVZ8FJ4nle1qFi9D/00pgpuxmQHtB1b8SBcLLgAwGyWHPP7adcfXiEsxCcyl0
# DATA EgGGUyCMHlSxmK5ZiViQJKSM46zlCwoBQ29Sg4fl6efag86hfWLk0YbZLcDwPscMu5CF/Pez0dFSCN1SoTVcf5mR1SQZ92xzR9KD
# DATA YdAajoUdQFJsmqOgHpU6NBnaCDcKRctUl1Cv2d3/f60UwV8qDvRSA8HUoSCtSoHsDqNZ0bovswrHq/d0dkWHlRiFaKIhBbrWw4rt
# DATA DjKa43Ag0JMcDoK4HKMrayMs7/ObcK/YbEqsELZeUJxSi6yBDI2FykK+RAbeFnkhqozhnOvUtz+LyvpRNKoRMjd81ShW5iLRhgdf
# DATA lgWIpNO/5lKBqnXreSGRrMVhSmbhj6QFT8crJUO0YIUlFitKT/ysmjH9pLpUtSQ+l8Yzg6cwdUotyVyKc2lBNra0RATDEGjhTSJJ
# DATA KXyUy4NhGVUDI0xXoK4BRBjyIcznSpf3wTUR9yz2EIEZBrHLNVY4Ytyc45tnuWY7oTd41klds/8sVurveHHSJmmvVk9CkzwCy5yJ
# DATA iY9cVJN5sUK5DmA3tdHwZ0HMW16xYLGrdAXFwxf2aiu6KnMPgBp/bVqPNkJcjeRJB9+su+jqF+5Ne30QfrS7n377gnBgtgbPBQSb
# DATA DdGmKyYttazTKbhvKe2h5N6woo51UoVdhmxjonzPKfB0znLfwok0eFQx6bmF8Jagm5ZmU8w8KC2nlemkg1O+D1cK4Wvvv3b0Wnfn
# DATA tXdee/Ta9t+Qb5vX66tRfYMVTRdwzULEh0B6hIFDFkWh4lqjcWSXCho9EjCMIFbvmJQCC1q/KhchRCWbwZzVQJHa6VzSIwQbV1It
# DATA KM5lOZJRu4n0pTNZvjelucJ+l34xv5NaG2uk1FVjtOw6jOR55uJ72o5bY4LnFAVqFZjE9TRyJaiDeQtDFRwmS6e4crlNB7Ry+e+m
# DATA PUyfq8ZbMks3qMksVzM+3QAPY7cQM/XJ0SzJYM6mRsXur4UwmgpbygEZbJ0YPCEQMe1TbiSR0O1XbuzdkpHywMCFlUJuYpWyud/E
# DATA t2StQavqOC+bjTEhZ5NYmWZzHLTMFL/IFIKx3ah0sWnWEw8+rM8E4jisylJdRYyXgTe8JTbNWIKuGO5Rv90RTAwAk8If/MDx9svV
# DATA 95SmmfmvTHBkz5iTLlVhI/O8GgqaarqqRwsaZKehma/OdGs1xsrhK6oQD4ZJYqnNkOQTqqwUOd2jxNNiuE4S2pwpt0n+IocmMQ7Q
# DATA g96kxY2WHNyYWhqipORe9M2sCR/ojBsaNsRTT7xiaskWyrEZxcQhTxX0arA9GY5GiJJ2IJFoY7pUCZYDybwwkVYvFm3m7LJoWRJn
# DATA 8QBBa6U7lRjBZ2gCXr1fScwtNVpp3FDu7UaSk4sfUobywBDfFJRR7lIAsclUUc/aoNfR4wYOcMlNwFzuxutJv9MW6mog6Kdwb6Ho
# DATA D9j27Eqqa5fcl6wqrnQrcrc8GrGTZPjVYdTuY/R29i71Dj5mXoFHprHfnTnfjkeGRG4AqGuJb4V05di1J6SVn2a+QYdtMvkAXlz6
# DATA tpHYMLSAjWUgV53t1MuHp39RmlU4BrFuFcH1QcnxDSj3SPv1LZ+xvkDVXq58kjNUJqHfVrknlu4HvmmSc18Ta3MgRx0D8jLnT848
# DATA qdi74txGynLBh7ppk+YM0r/PPE7q3ATnvwRdY2BqRs++Ov8kOPs9nDnxEuci8I4AKkAKS3nQ1j2qq49Ra/z12begrQTF8R9BZfwt
# DATA qss/4w789kIzk6KZyMG+/Xtwq98+hgwepJy5ep0Kc46bN+XZQm/Rb3Pgiq9Lp7ZQkxQdTK0Xfrf8clLiBGQRDEWrtl3aZPNvqRqV
# DATA 1w7acY4b/4E7Fnn7k6IQjpYFBbk1jjFzkHRWriyPD6bAzjbxTkEaOUXfa62W2DZaraLxJpgYW21+pRAqLT/B/IM6pAZkEneGnAgg
# DATA FuKKtJihvlLKEaT1jPpd0nJS2BaJT2yWhV9k9SMbG2u+COsGzXHSzo4sNlQBTmU4osBPmRMGLc8oNqF9DhOwTMd9U+Pn7V4ZFQfY
# DATA yoxBKJcxbAai/45HUU0lDEODYk2+g3/grVifKuFXxTBOCk6qxi5NZqZ3cFhKpnuExQHwIXL6Eru5I93hTcP6bftNIEXLY5S/jTyn
# DATA hhxOU+/yIXyVpsuSpfA6jpkKkGRjwQL43xq3f4SuuVy86z2S2DhdAx1tlN+ggUqw/QvxWa+ymjqkuY16MFVTDZIRtb6hu9XMmlpO
# DATA vmjyNGu3kWp/82Eqmg50+J1PcvjdMgDgFXWWwF/KFKCU/Jp6WmKVgHlfTFoL7R6tFlJAqwVMpdUKPa6nxG5SvSRVZo6fRMez83KA
# DATA GSFy0F/H4GYUnv0bbuWf0+6d0yBkWSHBrvxm4DGZssq5RIZRzlGEabVhR//2/LdQCRRGBlXY5L+E0qH+SiAo8Tm3BhIjYdWf4rsf
# DATA oSUPZTghE6BIVwrEax9RoiXQlf+jkTMcW/YCaBdtWVgnINDCabMG4RnkNGCQ4jGlRCos/tcI4LrK+C88qF45/Ht2/Nfiwt3Fu27+
# DATA 76Wlpdev47/+Y+O/tjTMOybqiMaEwEHa/UT8V/ym2JwEs9zrTSAVl3RyYGkvzhcDlkSNl9kTW+yf4EeKv3xEGGZf/LOPD7uQGRnb
# DATA 6I/r1Fj8WrelEruVDOc9U2oqWV7wLC/3ALCiNzkmA27Vgny2Y9wL4e5CWPnZEBzoIXoaDjIfSJ928mg31Yqh4VAk7a7FokY2suLk
# DATA G9WlO02FK90ZjgFBVcMAYRC69miltG4GHILCV01Ym+JQip/0UiYAqZkRhnENtuoP1rZ3tt4PbXwnE9mJyj3oD/cK4U2J7Wp5JkuP
# DATA EE/FF6nc8BiwBDU7eFzWB8kmUavjmeA8aXMfQP0rG1uryYTMUFImFK2as6QjJrnLe6bOgMadU/2AS9qVRjrZq+ueAfWKskZESBJz
# DATA 16SZTVKGyYpmg+4meurNKE6uwE/bT6Ky1x5KcB3wIADt8xLzNvCxYE+QJ6iJdm5Y/u0B4XXBUeY0Tx+1wP5SHc0+CnBuiEHv7xBC
# DATA ysB6RQqGQAAozJD08VEzb5FNuGSnsFAs6RU/jKVJ0zsbGwBf+T4S9bbtFkVlyLhdPo7aGGS4hba7ZfQx1y7Ww/2AfEhJ73+EtgHm
# DATA 3jIMRRz4omftjqRYmbSO2LADCJ61EBTRtxznMmRH5nUfb+Mww1Oj7vRVYoOFGk97qENXPxPCOq051mFK8gZW2sNaMoq3VlSiWtOl
# DATA oGQsuLB4muBf+LI3OsNQ+ve6sWG9sIwKKRYMGf9QtAMUBoKSY0q9cU+GM3vy2LfL+xA0fLK4VLp35zT0OyZCSXlZ+MrG+s7y2np9
# DATA CzA76+s7G/ZGogj5IkaUm9AAcuEXw0N6On3AF+MxfErYbnoC5lM4HgaD9obzmQ/69OMqVmRGFRcJKTlNRsWivIHMyuJaRrxFipVD
# DATA 744XCJbxhMWAlz4NqKFCkXEEBqFqfZQxFblifLzwQEaRFchtJ4ghGZfUUMU1zRhOx3DgUYhIPUgxB9CzOe7couR+RK5lKmA89KHJ
# DATA efvITowpHs9zPjgb9DBhLwD4w2J+fOoFFtSL1qPy91t+zJQpTmyyB8c6mUMlG42HU+OJzUZlofH2UqKRNsjgcBPr4a6mRCt6naxp
# DATA pFL6kUglmmrATGxtCtIB8+wAkEmc1fVU8RplXAe4zKl7GFdkLtRwYCqBkxCEmJeFJe/2pFDMwkrMmzKl4MuZYsaa0siQ7z1cTjy/
# DATA uLCwUCxmwydmD9DGe2IL8edK9nn/5shNXMwJ8k7MrmHLgU3L1ZDDdIVAgA5hp66UQUXMzUyWnEs965Nh5uYe1h8sr5BsSWnOt7/j
# DATA /S/vFigxFNjegYG6KKZaQArclZTscjqza47dKjkSEiB4OhrhYXlGI9JaSkshtYU2YO3Mll403LSosCgOIkNZ0xpHQuyDs4J0jahK
# DATA d0TpNJHtgVdMSvcaL0D5h82AKEgP/Hd8x5SNF6O9wJyMe2ZWXdq1w4BDyMhUlyPCWSmwWqYxjzCjpUTB4c0aXsYMwzA8ddLSouVA
# DATA 4HFRmXIK0hpMRwc5qVTFdqhTMZkox/OA2tLyqKLc7eplDyjf8eHkMgeTqz6UuKHw+9pfxxLmjYVCPmumT89a18CwSgN+8gyRKCoH
# DATA xoBNzvrXK04r/PA8WhZIOujMap5aA1Rzr2vicem7xXyR6l4en8/37BIR6SYHdRSTuFnY6zNFxocxdhZlnqbMOnEkThsXOGnkP2VY
# DATA ft6NZD6aC54+kicPGFPjp8PPKK8AnSb8gNuXOUoY3uFKyzguzDxcOOfOHEeLlzxWXOpIkfc4kfMocXXHiMzDwRWcMS5+vkjx+9Pk
# DATA MZfzJJL/FOJBCTGRJPSRA/NfuLpp7cglbgpWmia4g+9b1I1XlDiGqswZcuXp1UJYlNTwyiZrVAuSzyJXJFOxtsmQWhJcdfNNaU1r
# DATA pnLJfQ7OCMsn0h8K849miRdITY/WHmwt76xtrLe2Nx5vrdRDK9BWeidx+NGIIG40Uxdzq5+nS+58mdx+BGk2CBbKMlri7gaFaz06
# DATA P2mbBfligtJfqeXg2ikDgMtJpX97tLb9aHln5Z2kBRF061y/4MtI3LTBSJcrmh1ChM0/++6FkjH1UEctAckCNchzIrrasfVF1o06
# DATA 0JY2zVhYR8mMbvSSmRo9RRBaQikIZymP0Eqn2lWbnmbMOikvY53DwO1LNSHjOBao7DJnrgZI3EZG5PpWfTVMxy3Nc2hykXDyjNp2
# DATA fevdNbUKX0WBIg7E/o9mrzIhQ0nLF+3mMcTBiSEI9sbDpzEqr0fTSVyZS0g2DU/k0k3fwmkm0kn6NKyzM1NfwoTvCgQpe5XUwogL
# DATA MmceAzS3hEwOREBLIom0mgbiYRw0dU9yItvqjHsNXk/YUhas5G+CbDEXAOcKmEtKKmm4IsYg15ycsa5rPYDm0Y+muT1wWzGtcxZF
# DATA Lj+6v/bg8cbjbZqSneWtB/Wd8GI5Ao2+60SBCzIQPsG7nFxbKDhQESGG6FU9IXrKE0BbkfgSnv1OlY/MFARhIQpwfYPp0Z5SZ6DF
# DATA GvlIwMBojMEGtb+pYEUkIvgoGgOOQoyYQog4hosSo9hAY6TM1uBxhNm2lUiOLeC6c2sl/pMoIyxL4FVoI4xllbArGpUxk88VEAYj
# DATA ZIKyVYSsKgG1J52R8RTM2h7kyxwcaNjeTTF94vyNawsmF1rED0Gj+GvM0MGWYU5UVtIPgPeXbnQGOCXUaEKAcnaRpgT87O3vR6ie
# DATA WdvUpR9BwCWAdQZtbGclWMcdQohzQMftgeGuCDlCI4Ar9DIJR4Z01rfWviSW90xUPEMDkV7BLPWBFEit0wVzEd4jHaHDuIkenjX1
# DATA ZFJ00I+ZLTReTeVhXMCJ8nlknYByeHQWny41EeqESe+SgWdpx/yZgFRKBzBb63F6NQL0q8GO4JNqQmCBkZOP5Kty+mC/ehIh6x3H
# DATA h70RINYOCO5IHrS6jD+ZsCz5dgtzVL17hn7At3PkxPpKGg88Gd4hjqIN8bytyRCpxSCFnGYCvSgugTQ6l4LjqWw/bOypuNYflfzd
# DATA n5I+LaF9jfy0jCvDsWOrVG155YL2JbcoR87WiODpIKMpnoXFYhav8wqizDAldRchu/AlvOuI8jyQ+7OA8fmiDbOTzGxmZpUgCqbL
# DATA ZnQoXSrQH8qOSq0ycyXbMUl5/IkBsgf5NOSNIm9f0zfxJcQ93Qsp5klHOMN119yjpCSSnMusMHv3HOeivzDQJNWSsWxzWkFeytTG
# DATA lV4iyp9AZtgCTkcp06nTtQxJD/Pk5po89CQO6Yk0pVKaheuJJZQMMye/WsP11Th0pbSBXvFVrMUw6RxRQpOsx5d31pYvvUQNZ7OE
# DATA cUNDMVjEaqPEcDle7BlDwk28hKo1w8kzHVkBU+vqB/kyeIjIzMd273nP8bZo9s4z058klxeJ7mVJNSicDtpP2r1+e49AVsI0ffSV
# DATA HCfT1dTULkyeSA0MOThbXNobDvumf7o6kmSUR9HLVepnoyoOeE3Hfx1L1c3Ut7KK1f4/qWR/6gFJVafodveYIWEUyPKSxDQBsAbO
# DATA uYtbxNFQ8LvhoNfBrNz8PEF2HQKgZeKhH6kifCBa/uVy4aVi+/nbp0PHs38rQgOvvp9cMEUtbYz100BINnJF4v2MlQmlOWglXmj8
# DATA lC5Z5STbYa/7jGbYyB1Z7FhjgUoojEz16vLq+8pHiHdVS4Gtwsm1zlpHmGvhDnEOTHjtyLgkuVl/KI7T+fXVG5t1sobYaut8enaN
# DATA 9mC1WLY2pUUUsJwlmQDqgy2cOBJJ064Qg/CpPokMgZViAWKzR/FmcWFBIU50hv3h2FOsaSc2SC6rraoVDFah0C08bZQTJnU+xaSo
# DATA lRzNV2o846agJbmSpCoVdGHu0oaqbyJOLKTpAw2enF0FbopG2wmEogC6Ym8inmN1IEBRgQkxGoHGBzOXSmXfLPngzxYD1oZ+1Rim
# DATA PlRX06jiOXLJh2faWdjMAdqC7bX1BxK+FTX3St9nkiKruzYwjhEsV912H4xELH6CaRARJXGeOKwlrgRSqzs5bE8MvQJMPZeIMaNA
# DATA BaSSOABVGOoZJk+HZUkQOqOjtLW0ZTIcJIkK41p2u8cI1ZyqK4Cz0op8jEQV0aoWQZzVAART3AulvEozYHWJQtnUodwOLjREANpu
# DATA IpXhPkZ+fpKwbHONtqsMujfJVnrCCa17WhVAy8YRm8wjtVhPtNBq7iFUHA2Dk90BrWbMzstjkjhPVm8vLC7sDk7NrONHQ3EopeRK
# DATA 1NkGd6tJTXkiyP/IGjtckKC45wRFpq9sCbP1sSsvFQDILbwjgo41TE1AxM8zCA2+QaCAPGB2qUjuXO58NOnM43PzmkBIRQfkQF0s
# DATA miliFNXo7+C6Qt2yp1DDH2MwseBdNZkGGCqX86LZrSpRTvmVEJmmBF7pUjjnBzTyDdgx2jqlnGQMsj7yWyYyi6CEuEXpzk+LTpYs
# DATA ftM6zGBupPaR9IYyGZcne3cKB3tnebu1Wt+sr6/W13ckP5PanByQ0WkZ6ik3vRE1WPajHfuz1F8Aq1idVS8AQ+zCDTd1lCpOl56q
# DATA qqH9rfM2CjnCpu0+o2PRdg7YkIJ7D8WZUxzg3mSPJblLBmKETH/1V+0MHgFLEMERZCoj5UoMxwDByNuDwBhE3Ie10ljxCWh1E0+A
# DATA +8ppqmHkITLnAUYdimmmFiMFGiglHAzDiyMsa1if7NfyPz8bjjn1TRuQ2YZco303NSQ3nxrwErG95PDf7reoAW5ErtGsIllw1G/l
# DATA oejkUVIlqkD7lBBfHd6bVZw+r54AVVTN2FxeZzooF544LfrWzyn7gwFqaNeCtf6Ph7hNJZHckLeaHWMuQQfqpGCgF/lBvRxc3JTV
# DATA kUHKEjcXk4aGKoN31GJHLRe5T82DitUgz69uexIliNDbHJ8/mcl3NeAhl5owxiUm3avFTg4/n49vJrbCC5ZD6avw+IAh48kCeefO
# DATA QfFmujUP9RdzGR636o82xNkdtQorG+tvr209qjvgG/birjqu47Te7T3afsNRgu775SCfdzhmq0wgZTStpazkV2nb5DSXmRAUbovU
# DATA yyh+S0O4vMq5Mw+ilDaScT1nVUbjNGsopgOAGs9LllPMTKziDF/CnzllaXhjZVXWWEtoAdBI5zwVCrl43FYXiqlxtVyih5SSbYfs
# DATA tSBLIGGbFG7cBoNQUshtekcd9B5ZxJzcyPVWxV6naVipxh5ZMriSCVxBYCkKQRO13HIfkPpiVu97cFUhaIcYqJ+bz8Jb9a5lk4Vc
# DATA ZChmrG9XvrhALdY4OuW4AMEpoomnCuOp6YAO2onYDTrM2OgFHEiUMHh5I6kye8k95XwTaHVwbNTpPlf+SIyZiq2LQ+NmhmSYsLnZ
# DATA kLkwki5MrhlKoKleWURAl9jN6XQqt36DU1YTab8UY6zKt21opDQwDi0R55TGba8pVy5XJPqSCGCmz39SVC/a9bCiycSTl17vshgj
# DATA DsCHsKMgr6xnTKWFltdN11DKFmVGHafNZYk5tVYob7bjmB1HJUEwWCAeeDriN4y0+I36HMQT7EjjQCymQWfTVurkDP/kRExtwiMn
# DATA l19G8aIT67pmy2xbbHO1gjvyrQoZ/x2Yrsyi2RD9HbqhIOQ4Nnii6cTaYviONQ5wjSLCIP4q7v08Cv4yuHf37u17F/FGr6+/a8hC
# DATA 2ikVPDl6oIjuF8bh33rCwGsFIzSg3Ly1W8n+XfwBZTTJ0tdBLEnlUQIxSTls1iyHTXOaHAdNe/OijGlE1zIf2Mrj7Z3W9uP72ytb
# DATA a5sYIrRVf7xd576BOoSKFoxjd6Asei8XDkN2TycExoxn57gkS2a3Hy9qqVheSqZ3/k9rpsmhWqRp9Oei89pVsmzsDDGhgTTNA0zm
# DATA QFurEy0VhoneDRgvyhguOpDoUDv29nV9/ij49eWiqPOdMlMC5FLGJonIwY1pyIY0G9yApgNBaa8EKwwqJ5LGjJ6IM/J6fYUX8l8/
# DATA XttyT8tpbUg4H8DUdPOAddj6/gtnLaTXvDkLMwU+LfndPBFHrapqMx68PIm07BNjCnqIN4fL6WlGTrXUSYVkzjkWTsJ5TA6WEDii
# DATA 8aTFvLbFjDVORiYTuyi9RLJB15qTPvAJ84DLbE6TLye3hAYTUNPIxaM8BFxnMjkej2kg3qXSkOg92PDJpNWe93ixrG68ty4W/mq9
# DATA df/hxspP6qtitMROB8I6lgr+82A6xh9zLp37cnvq+2nZPVMoJkkXOq2e3Nzd9zyPZqbwo21QP8wbQTE9Q9yFPAFRGjNXMw1QseR2
# DATA RTXTSDHHG+xlcgamle7LHEknW+4U2k/zJZrKY8/7M7LhZa/uHIv4u7BqXd5KdWF7WJZV6zvKSvgq7MWU8TSOxCyKL/3jN/HQZ4QT
# DATA yWiYOIL4bLo77PehvoAcCipz/+ltPj6L1tXZEq/eOnhJ6+TV2BKt7f/KbV/JrffmzcJJ6JrCJFL2rN0JWWZSqNFHLnDOmGVRy5+t
# DATA 8vK2t0vYFTItZd95Hi+vU+SsxJOmU+TF7FcXt4u9jLkmt9EimVUvQ/2eDKlIGhAse5l9L8sAx4UrwxqWk//1NGPhhQY8xcRowMm/
# DATA hPHscmYkmSmQa3EyLmfm3bsK+9Blc/Jd25YybEvfd8LCVEZn5iskupqObQ2jI+jr2L8UFE96KhW/h8MvpHeIq6UsuNUVdfyh4Xbu
# DATA sx0kTyQIBqF0pOQSWyOnlOGz41oogU3C2cglOeFKGJfCh0kxd1VnxlxDzyGRliHDhpHJEXUMjNgeh0p70Dkcjmc7ca6ubdVXAMEC
# DATA fUjqjzZ33tdxlD0JD3ABW4ZllVFSnYSUMDojRH4EiCsaoKxYz0u0GW0l4LSrYmQU6Sgf3HyhMFsbPzUKJZI0wttlrLI/cNhuS017
# DATA tcueuuWldXTj0fJaQlWJduv8CK6kSe/1J3RO6kPsdE0UUGE8aXnw5FlEq4acURnnixY1Y4oYeDR5CiM/c2xOP77qVmTOnERfEDP3
# DATA V4I6WvWfrm3vbIeJpUiqG2Y16aoXYn+W3qW3b3U/SeWmx++yjqkZR8wTg/a4c9h7EvHJlstCt9tgOOhEb8oE9IY67dVgOkDghEjX
# DATA 2IOsMe0Bx2FEYEyhxDF7Y1j22smX60tTyaiGXdDF2ig6l44mwRayQRKcK8D2TOgITzGXRdZykSpwn5CDNi+P8FPLGUw/n931EsFx
# DATA tYYfGCOhX+4cihcL+F4xAwPcSuUmHuGtQ+vvPYr62uFkMqrOa6D36u0FCnXzPQzTLJdBZaxhgn06pKSFumS22wKkObHjd43oxCp4
# DATA Vgmaj8vglzmKKDhTiKmoPqkGDcsdRFVVdBTv4QhxgcTz++Hi0uuVBfG/xeoJXD3FEBlXU09MB944ccAiSNwqj4f9NPcSt6ThwQEF
# DATA Np+E3XEP0xGTkbIsdUDDkdQfnoRH7WdlML3DQ4sLR6SDfFbm/oa3w1O3Aoo57RxGnQ+whIkYO+hquPJoFaVLQXXIU/Hf/QiQFG7w
# DATA vOvBgFGYR2OrkJXnqcwbxYrgPoPCuPaXMtwcU6KOK8MP3lqoLhaLlQ4CMxSKzhPiFiMniAKFRANNv4tMngOb9QXB24BLiQuLSxSM
# DATA Op60RtG4NwRPunBpIQ5PT9M2VxjxhpwscYybCewBRzv6aluoT2SQe8KJiKYlOc8UHa+bxtuB2za+LIMlGIJBpc621CZkf7beOFFv
# DATA iFacqregSZA9ByZL+xtyF7gA3TRXtkhT1loLScdVSTH7cnFnxUQHDQO7jDyzmABdrC5VFhcrPxQiyqg3iMIcTEEZPGF0Hmys1u8/
# DATA fgAPH4nh68G5bdIZ1RZCHEXJD8I3FqpvIMO7c+d2VfxnfJ2fdkdIxTIizsdv9DChT1jVF5lWHQ+VTFmGMNjqPPyrr9HIVOdZD2x5
# DATA r9OYySbQSOmSJFmY5eC101k8mYSpshSmxGHBVe9/N+53Dvey/YurCKZSSFKKY8J2owCS8+LpXtGCrKAvpy8B05PqEWhq1DKVoal6
# DATA /xwa1O5sjYI8nNm6Ta8iKrdN7NSNbCJkURtSjtGeMXl5lXf6cYygQjKpb2V5fDCF1bqJdwoS+g4UBq2WmL1Wq2i8WRH03WrzK4VQ
# DATA RbgDzRLqcq0RKn16WcNAE0gLuveHBOUz4UMPazK0/WU6jhRfLk/Hfb7Dp4EyAJPjDgZildq7lT8lHlUEvTB8BJ4kyxy0isxrGkdl
# DATA 4Dv6F5VEspGLeSC3Qh9mQzNjZMplIF/xNETh1jZRBSYdYAzp0nSytx2IQpToETkwNeGuNUT2eOgey772juw0pFTUMyyTrSrUOTKg
# DATA mGAP/g6CGKpdj8WdGE36+Cz+gadjjTgFvyo2mIKXUlyUCfRa606PRnHBCzCO5ZKGA78aeOb42+ST0SAW5NVqx51ejyGmWZbvZ7Uw
# DATA Ci3FLxrd8WFSsokZQFcwfZ0cczF4+gq8nOS51DRi1QKnBSVb2wW+mKi5cttTVHOhXnUseHroJVD8rCHm8wJ+VxY6einVadLTqRlz
# DATA gcs6gzokAJhq7WUm3OUZGfW54M3uKBn6NhpvVo5colUG28pokIEX7LYFLl6+Ys0hTQATvwd6zlHgXwZhZrZDcne391J3fbFajUWD
# DATA Sli3KYYvs1JlGQMJGo8Qz6se+mchHR4JdeWEc2CoxbO7KzdFI3MyK/wTE4tOm928CzG7Wr0BVx3RF0wX2VVfnBHNaoq14ydA9JUz
# DATA dEqziunrhNwrKbU9xLRZfpTezbZ4eom1o7fnJHBSwi6R7IUaTmmiaCw0sys0RIC0s6VB7tJv/ipmS4tfblc1qlHaPMmSTUu5RNjK
# DATA JjmNuSVEXdGwFpqNWi1sUqsF67DV4hbBHMe9g8EUgRUL8LXdr2yvPdipbz0qBfr3O483zUTzdJ3+FKiAUsCpWG62xEnsWOtakv4v
# DATA JHvPXdr5k8SF7eNY0GodatGunKBhGT6JRuNov/csw//Thuq10vQqUMNciTE9zRNH4Rgzortoz+lSjWjR2T8HZ386/8XZ52d/OPtG
# DATA /PtlcP7R+cfiwnPx88X5/332eQDXzz8Wj519e/bZ2VdnX5//5vwfxaNw/7fB2Vdw5zm+/PXZi0pw9v+LZ56L4l6cfwxvPz/7DMo/
# DATA /8h6LoD/Q8Uvzj49ey6e/Ob8V1D534tHvjz7OljeXCuLq9+KsqCm529Cuz45/ycoSFz/VHz/jfj1XLTAafBzbLAo/+yLsz/iy1hA
# DATA xT1lkw53eWWlvr3dent57SEPyL+Jsr4Vjfpc/P0KSsvVb670T/jyl+J5qjQwizv/NY7IOzs7m9tlPS6lQDz+LfbiE1HkN/z91+I6
# DATA vfaRqPA3/tF7DqMXmAPlDMf5r2QH/iR+fiSegin6FzFw9Bg09ivVfGvMzn+VGDN0WW+9Lcaq9Qhie+6DwWjt3eWdOg7d/0yZPOyg
# DATA aPcf4Kec9m9gBMRFoLzn0F+ysmDnoBF4yejkwr2FBdH0/08WK0ccfz8XDRc9TjRYGiR1w7GhDol+e/a781+JuSUavAhZBtg8HDQc
# DATA zD9yq36H/f1cfF28F/ykdz+1YTo+wNOutKXzO/HlC2jnJ+K5FyW8i9V/DYT5Qv5+zsOIBFgNQL8dV+fZ5zB61j4a9dEbMNE4pFBu
# DATA msUs/h+qQbRKkOrvgXjslmFln4vR/AQr/kg8jGWJeeNXv+bp+vr810DpbgFIo3/Cnvz67AtRzJc4Eu3pZGi28jSdKUs2iC5UmkML
# DATA +eHsX0XJME3PBZd4kWAcnpXCk/kFUiCsxF9mLGvx9b8HZ38Qc/ILpO2vcSa+Ek99I8jnxdnv8Q7V/RtgZ6Ksr3B6JZUJrvYrUaRo
# DATA AtwV9wRRflyBTeMvrj9/fp9JX8hAx99tHQvic+/OHfwrPs7fpaU7i/fkNb7++uLSvb8IFr6PAZiC6k1U+X/o/N+4cWMlGk8oFDsK
# DATA 2EkJpHDOK6uN36RbjJ4GW9ISJx29KEwCg7Z7R3ieldpg+ZsKIl2evAbnJ/l9GM9hHBFYc/q9vYAvw+FCPjJWhWmRUl05Vl8FCx3B
# DATA +WKOCmTpWBZIZ+mSZdhq0cW4FOCJhpXc4igwiON+4SYcDEoIcsphufvtXh/Obcyka6GQRD4HHil43S+QH0peuFkXBwHgvILnvjj/
# DATA e+a2wKqZV7I8BsICbhzfwoNiZySRzZLhXiCzFVV8DEWJp77Crf156CLTGwK36HyhEXJPwA8R+gKJHCE1Wg26JA5r7dEEejOcTuAi
# DATA WRwVqvVdw+0FccTJLtAZdrOyyDkj5EHSrhDGlXRm1BTYGrV748LhMJ4wnIe+VaLkQebUxbVQ+QOS95V8k+0t4m3wTes9oQghPKwa
# DATA RRZZXSMKNhDz8TxnvWrH2IMTWwfxEsXOPKKoSfwd7g52x7sL4UwVLR1YUPABIuEtWsqXQqQIUJgD4RHEaRYfheyB54UX5/8AxAAC
# DATA 5qf4iqCSZJ7pkYEkAb1KQgAsLizdCW7in5kN/vck7bFowBSsGg8iiGy86FtZip0oyb0wRUshc/wShMvgUe++SvW3FbW76AkVxEOX
# DATA HcHUR383BfcYcA4HF9ppzJi1EsUYbB9AQxVFAC0idDHH+A28OMVVUk3sHYPCv6gm2rpKwSzMB8Jndxd+iMa4wRD8HOAb+mZEAzSp
# DATA vHHvDjrYIKNQ1cpebYhStrcfymiTOOhixirENO3FiEkAvkITxs1/UywTUBOJiRz8PBoPZVYDCi7h52nFqoRVe2F3GMWEb2Aum1A6
# DATA Qs7sCawd8UsvPrsvOYONTVSeBKf0khFIjJ8BWwQqcmTz38NaANqiE93zbNfNqyhf8QEYB1zlnr2iYHEhPWZoC7HuyaBd295zlXP1
# DATA 8vN0gbmyz8BwDgIJn86ZcNT9FHYpY0QFNxBXnuMR6HnibJKDU34vreCEUiRLxH0iARAfwCBoyQ/8m7bIn0sD16sBzJOEYYiDveHk
# DATA MNjaXsYFW19Z3V5+U2xQnCLnCFwE8e7RsDvt9xAzx2BXo+lev9cBROMEEYhbgo1Z9ODjN8zMPCWN5OvilqSnURtSnZD5N46rskzJ
# DATA L7XDsdG4V2pOJZmr8t8Sugi9b8B2IKbhWyH7fIzCzsdSN4YKO5/Qc/6J9MMEc613oPRqQct6l7wEnLGqdCMQZAqJVEairAo+BpPc
# DATA mgxbsXhw0I0LWKFMDlaj5GCLTUg9KQmjMhg+LUjaqEwnnWIFfolWHI0KM3gXyntfBah3+5JGgY/4PsEPzur/BKf1b0i9+fz8H1El
# DATA 8dH5b+0sSJ49UAWRjI5nC1yG5StN9tLb6uXEOJ7OCExZEkPECeqYD6GMWOEhGQ/nRnA6+x80dCgy/R4bFTuyF3IUJXsZQpZS9YgB
# DATA /kjQ8NeoFfkyTDTd4xPs8wI2Xkj4AcOYAV0XQsiR1TkUO05lFB2R/aj3BBJ2wk8WUPpdnY/KdP/AUgzrCeWhlLXOw20L9uRCeYrP
# DATA /hcquz7HzfVzS9ADAdCWZ02R0B1T8fof8XCjRhXlREOeFR2UCOkjSz6jViejhj1mExsfEARIMUA/F2seB4k4g9Pn9mR41OtwXe7A
# DATA qXIsWwibP/JXK7rmhp1mzZKBWIhlxSlRcyMZyMZZrGzSSw8lTXR75PTTjUKzH0afJPm8TIYkE58SqiAkReIDulgnoO8cwRqvYfQd
# DATA uc4jDPF+71ktrEz6cTn0zCbCJQ/jyn4XOH/BrCR8uheiYUmw9Kh95GbNgmtsuEx0zHhivz+ND50wQKgvPh50CvIZ0YfBsGBEcw9j
# DATA 5ZNPk45B7rQuIVKxb3QBuRtKjKlzxTxawebFhaNocjjslhgHwUHgM1OU0wNWdJnMRG6cCOFK8lB47/Ybdzy3gZ8F/y1YGC68/noW
# DATA j11d3zbbXBW8QGzlf1DGDuPoB9x0bX1NMY4AbQTSVoJs4Z44UzmYY6YqqUJIK+xqqCHFJIaa+SqxDtjpBweFsNEdxM3dQXgLu2l4
# DATA Z8j5ivqYkRqSYCi3VfGO8tGLxke9CYXeF07gTqvTH067+/02mPRHPbJ6hwgYQPNGXgjqIU74Q+8edIb0Gr+lpi7lVZkCgtpJCSfc
# DATA RkRHnOTI0zgQA41EFGZvjGKVPGTUBJKfetpItv0E3VHEiAKL4x9j/qHyd1AhFUw4MSu/xNk/A3Eowy1Rkdguzv+BBPiv0dCL+8/v
# DATA 2ADyDR/oBA2WlfrsOVky4ZHQQYYz4f5kXxmeJ7dI8S9I0p+ffSEqA4vVR9oA9wlueMZisOpndneZECKL7VJpEKJb+dmwNyjshycf
# DATA nIL9/Al46ZMrSskafpndo4Kwiph7l3kNOJsbUhtSUCmQbCeHIOhTwtlUDFYw2/kRazECQI3EoOPQgIas3NotN2/9WF+pmOCRzZOl
# DATA EiQOxdJmiy9pKltaNJqnHwrOgP7NIQdIUGvDW/j3VoixEEj1siNmmlic7X6s0UHtPVcXnnhcfp1/0h7P93t7OhXwvLg8b8mFaQ8Z
# DATA sqLME6S4KFV9S87ULQwACW+J126FyTgQO4zMyDvkajuMvomSY1JH59eeOD5iwa0aspRbwMWIurHYYt7mlmcmTjKcmMyzhhkkI93i
# DATA aY3AaW4sU/2IhYCl6xR9HhLWeVTanaOo3CDibTYU4ilABXGBs3mNQ7SC66DLwx/hnPgxMrs/WsyO20RiATU2GV+uNdr4RKZG+wKL
# DATA SfFAtD5/hkfUF8HyyqO6UvfGaPQWm9ko6ogDophE0pk8izrbmNTm76ZD8G8MQGfSRV/HzoR0M/Fh1O/L+6Q/EYJge0S7GHZEx0ju
# DATA 7gIN7YpPaERO3qCLN8xrr8G1117jFhr0QcmpuMH8NyzOS1q4FcogQjtBath4POhNhKyxakRCbEW2IW3n4bZ5Rt4dLO8LWabGEV/l
# DATA IYiIEXvYBRwuzbXtDt5rw27hfRZ5k9UYDskR7dmBQAIhJMWHQ/Hc40ft+IPagpDudgdq9Gs3BKOjMb0V3tgFJRFvVPfu3LnEAOHi
# DATA yTU8cmCMQRHrSgxauw99auxASeKtjcFKW8jh3fa4drMs/hcs3C4t3q0uLFSBT1ld3xKEJfbNn0fd1ajfPt6OOrXb9+CpTVDKx3AY
# DATA qE3EHovlr5Fls0mjG3XvH9ew8bEaWGcsPKExl4qKyRUQI7EkKJJlhCo9U85QQAcYfwH4JqTemxyqWM2xlGQNX9WGEcphaqXFT9Yb
# DATA Wr6stKtjIAtlerPCRGKGClRRY/AVO23muhglo0BuKWtc8qaUaTl4siYzKyeftDj/dIyD4r4FSquRP7TEcUdVA264MbvarnZFWpfb
# DATA FUvf1a6gxqttR3JDm0wf2IS78ujYcpqWqrrZ1Ziu6her0yAho2rjBNquSGFQlMyn0HbFFKH9BTvhqSRomj1hUdMs/9LdIPKuWol5
# DATA YdzUpi2+0k7ocxRmMEkD2ppcnCsEq5g8K6aQDK87WxJ9NfhJFI3QUinxiwK5FeOJG3J6Dzr9KaCdB+CZsTechHHQBzQCPpDElWSW
# DATA 9EY46csgUl6WVWMwrdVMwZ7cKdMYXtFCQZGXvPUsrEvzGTtdJm0EPEwWCKVf2USCrpGEedKPPfncWX4BPyUCbDN6grKLdRfa7MN4
# DATA 8sosZF749vwf6Ph4/t/JMQMPmGichwOm2JmdFEDkhi6qbFiNaRbfNG9BS5o53MhneHf73ath6054WluKkUt5X4P1/WcEWIIJXFlF
# DATA RiKZePlJD44rBj/QKQclAkkU9IcHFcdlPzz7V8OxRYxoVRygDL9GhOTTuUcjarvuOet2Q9Mlhh0W0cVmbX2tpB0qxP/Z3A4Ru9CR
# DATA mpFKLd3pcvH/RBfF6f7T1sG0Pe5+h16A2f5/i0t37y3Z/n+LC7cXF679/74n/7+dCGzb7XGvD4APMRhaIG8o4xA9fvs9IcViNl3e
# DATA jkqkf+8NKOksWCLGlGD6OMsFcL8zmPQv4O8XH04nPfUCxctczAOQfwN2kVRwocMORXjN8Jsjtz+/d5zY/B1HuTt3s70uosGT2snN
# DATA m8NYJgkQ++vDldbyQ3SZXzEUvjP97LbIo9HYx8BH7DOyap5/BKdtHQHxQtrcMBxD/PtbuCheEdP6ZuDhp/tC6HoKOFVnn4KPDMYT
# DATA fHL+m3CmD58Ys5axHcp8IBKC8LCHZkpjkDfRdmOha9lIv2y9hjcrT9uCQcvBvntnIQ+gJr05AWX1AFpUTE8o4KlkcSEBs280foee
# DATA qj8b2Wh1urAPev2+CySpa8kyp9mGNDplagWTtOOkaqeT9JGtnwZTLFpfP0YdOpDD1ypASJCJtnC/hCVPbDNeSx4Y1cj8bZaPPc5n
# DATA 7fuvZewbR3vD4aQl2WlBDFuJVWSdiTgeiUUmJJphX0gyNVa5JFS/ZRhrWQJIQNNBb1JLVdAkXkR8WK3K0pRH9V4J7X1l+WHkpECu
# DATA P5d7xVF7/AFq1uklQn0hsIyQNY87iJYnhruMDl4/G+6JBS46Ddh8o+FT8VJ/GMcwfP3eB5FUVIqz2GTcHsQ92PbwYOlqHsUovrza
# DATA kTkBTF0pTUWGE4WL0Nm9RTPEqEkdIrRHqQpNhVgAeSq6PcrKOjmsox9FTab3oBEsUlqr3UGq3tAu0dQcAqgcj4oo5EbAOXPFXtje
# DATA 60eGlnFzGE9q89N4PL/XG8yPj4LyfpBohlVNmooOEaHKUzgAGWo6Q1uJHvHGggophbogezjqS5VY4ilqckhrqYJ5zq15olZC2ggU
# DATA mmSt0p+HtzIK8q0ycc5gBSiUR125QZYCCloWTeMwhEgMnziH86+nh73OYY1kpgr+KEmpzEwcJl4nZEHMPkXSEG+lWJq4Kb8BCKO9
# DATA pxNO8P5T8RDWUAjFD9vMIC4kdnAu0N7q2aG5RmONfE4i5TST/nh4o4KufDFsB5SIZBpDXnEacstCkVEvtzOjRE95Pt727z6Rih2f
# DATA vuVo5M/YR0rwtDel9GyE4/2JYoHPvuExlLYQNbx8oSzGyHpEEKX7kLhkz4QsjDUk6qkZ3eIIR4drS0fpT7FbJFqqi+C46QYW01go
# DATA x49kR7q9uD0+agH/BQ8KJlUkOnsPLPo2QYasFosxQE2bZ+vzYpcy618WPEaWL1PJgWwBOjdQYUghuBIsByDHCQ4mUVLHgLqKfryg
# DATA qugHPXbAN1hG14W87Qz7fQZYKpdxN8a2EW8vlwX7IZqrIS6kZnTiHu4wkFZkJKjnuLbc6UzH7Q7aLhZBW0YLR2cjl5yqWfSmzpAr
# DATA zXgBJsJ4Y9b6Scg2hkYTGyvOfUdivJ4eRgMGm+fgsXavb2gu/Y2xW2+aVDO4RM5VnEbyetmiWzh7If9CLN4XEP76qU3bZ5+/GZB/
# DATA Evo0fyktsKkiDPIDviEvfgtFgJkUnKLRA9ICo1Uro1C0x8vckhg7DNcAINQpm853jtGWE4nM+y7TUghnCHHArqkWbdUB5nq1vpUL
# DATA /IuLoS7FFf7ZWKw2FRaVvFZdbILaFVD2wybpEc37JsuUpTLLpGAxLmah6ZjNZ4m+2unt+dnv0MEdqChpGf9KafmLCTe+cF5MuyOg
# DATA gw9BpT/sfJA4l4EjPEKYDPgEKX5ttFa26ss7wYf0Y2v1vS35fX3j7Y2HDzfesyQVQu8XYuN4OgIoHIlPsj+G04vj2IpY+Q74ydr6
# DATA jol9ko2FksRDkWkA9ButtQfrrtL2J9Hx3lCIR2uypYViNiTLhVrlR2gxRoUN37OPpTBNxpiBAkycNsXFAvxT4isArNKq/zRDM52Q
# DATA BTUg2ctbGBKDmQEWEyohBgUc8R+Gs76Zzv++RTSE83/AiBvilX5tVGibPczlZBg+LmbPyAC78ZsczFqV0cG0XWAw7z+hWu1XqTo0
# DATA TwelRBH+udkYKFFNuX0ArojfkQkgU/+/uHD33p3brv7/9YXr+P/v5fPqK+rgDRnIR8eTw+Hg9tyNGzcecup2yAREVCKd1CqwTjjV
# DATA O6VxxwwHCAcHeQ3Gw+nBIUqESmrObRg4bMdgEFA/j9odshQA8AvqMWDLoZug9wVkli2ICY4n7wjW2L8KeAEhQqrv4Go1oWrTjQ/A
# DATA MyxrA1Y2HfdFXZUxtU7WyY0twW3YOOZUA4j3GLVohwfEJvbeYczzOcpOjgZ1tte30NVfSHJGjoS5lYdrcGLCOe/DBJPKRUoY4dzK
# DATA xvqOEMTqW4C1tbO18RAft8UQUKaOh/1wbru+9e7aSt0+gzFIHVKMUiPOPV5f22ltbWzsaNnG5yw2t/l4C1J4QCLSlDLLTxZFzTvL
# DATA D+rbGCKFWgzO7tIdPh2gIgcjpSjJJMPQUtaLkFN7HvML4MzRG4ipZNDa3r680xHkPBAvFOceLf+09XDjQev++ztYpRE2r9S2lEJq
# DATA PDwQYx1zdpyxnGlBUIChiGj2pSB6osNjxKrYhPDJ+DDYAxObWEdiHEb0TFzi7B5SLpVidIzH5PbTgMlQRoLDGqPzG1FcDZSarR5k
# DATA fMQLrIyiI7edYMPKo4oeLrB8FGI2z/g8q02MdIKsnWEXDlGfzGIuGyH1D/qhNIWNUd5BJAOheaJFKTgmOqkP59CiWScceThiRt2k
# DATA 5uYx0k0yu8+Drfr2ti12Ox2mHClyXlGlIPvl5NwcDEEthhGg8E/Bc/6WxVgjrK0GLPkA8vn6cPI2kIMTTWYUcBLiKKF/DmXWwL+o
# DATA To26y4DxLVoEJ2qkJEBSR5B0hnKJDSh5sU6e9Iaoi5MVNLj0pkIvgJcEsxBLKsI0NMCDBKHGUhsCwIHk1SQIFsyH2hcKFt5TIV/G
# DATA CqmA5rQCBuRnBawJImitq7JRxWTvG0Yvmg35ILg+HbWfFRZKOBVlty96ZJrFRJEV4izUlhqPqP1aTZRKL+IyxjkEpzQIUdh9trBQ
# DATA 3n22uL/77PV98eWH+01OmYbPFsUZdGmhOWd3gicG2l3wXL0VNE7Ctp5HLAlg9ImJ0IPiN/49bRYb5aU7VbcOzkK4TFnmRUFzvsx9
# DATA mNOQ3/H5tFIpLncj/66qw3CSvMB2jMfnEppaf6pX73qZvUAdnmcsVPuEoc4UpoeV9KYqprfRv9KRbMV1h4qd9aS0F6N+xNFWesBG
# DATA hwiTzt6f/EjIAwy7PCXoVg2xWW+Sqyas3JBtAHzDM1k8b7Kia6K62M0cizoCufxgk+YirUXp+u8BVisxdcG59dt4WpeXadwaOG7V
# DATA pjdNox4CdEcp8HKPp0cFVWgDC2xmli2YQ2EmjygmU42ic4ZqRC1YqHpdPty54kxgfTQpguVF+cx1e/Go3z4O2hhR14bcDMGNhYDB
# DATA Bm5UXP+DbJI1vAITqWyFqGqQst48EgQqN5I1GCvI24RkfStYlDdWxNAD3+lHgwKNqy+DB5Lu9gQzaljPcuI6Jn88YGMVblqnaNwh
# DATA /ra4sOB5hwiAGncTn5k3a3GbFBvborFk9GVKvyGZZdXPQp1Co357FEOKE5wt8ZJFlQWjnn1BDvEhVUTy0FMgQm9LcPsqJnoAEeFH
# DATA 0JAtSV1GvfKSud0nt5RTwc47fUEKljxkOFlKZbEgFmL8EuGjPzxgps+eDrznQs5USFXkycgpuQqmvEjmhMwbXbk2QMd7heAlitOl
# DATA 5EjGdrH0aywDmulmVPj9ftevXn1va2P94ftSp2opW+s/XXmYqWxNIBQoUQz4ZDJLZtVlrOp5CMqFxsMpwYo+c6dKT16F4Ipk2KW6
# DATA bCUYJb9ffYeCxz2AA/IZK4FuGiqCGJFOH1IY73ddPyiDS2nV6n6X4/qTdNlC6i7QAYjPVhDnMdFBoHw4ImmnEDZARqC8epPxPu7g
# DATA 4Wvvl187Kr/W3Xntneprj6qvbf9NSK59lYMj2uNRjGiiVwKdQyBlFvyiqshLIlQRteF0sl9+A6JRoedxLWQ3DymDcJuk51GyW4zG
# DATA xJQWGevTJppcVLm8uVlfX3VJMdXBSg03aFSppVXXAT5l/EOGoCbbkMQVV8ppyKOlPDvoZjFvyeIEDmGSgLgHR6ZsCjOYGOWdk+hW
# DATA CVYml0XqEOPgpHJCZoDf70jxAoFbFp9lfpU9NKY4SyMklSZG79DdTVt8roizW+dw0Kg8Xl9+VwzD8v2H9TCVBcu2JKdmlulra9Vc
# DATA BZLu9e91xLTP52g4lrAiGPRkz/KR4AEMgYR+g4CZQc95/AYdJ5TKdmtte6v+oCALkVgbqVEsOUZRnwCmg06bDhpm+Qz1YSm2bKMc
# DATA tT6Oog+kQJN4v2y/73QR1FM1WQ6cNgr20x4aTTXgZPeYgoHxRYXhIPttlgTtEf+CMXmCTm+FPeTZjSU6sKgnGlV4bCykti4/AgIw
# DATA PQSu31wOg4els/qM1kSDLp9kYJAh22xhHJbhA4waEA2C5k0GpQ9+Un8fb4Xkea7HeS866A0GKQXdrz9YW89dFKAXUJtgy0dAD106
# DATA KN/wJnlaCLngR/quvObQKw9U2Niqry6v7NRXA6MNTdyDxRMNLhewnYqsvhDHH8GjYo1pZa15visBoZLnWMugRafXBuUxkcfviyoA
# DATA 1PHJzL1cC05kjZS5s6Q4I+dllT89qfZYzKEshAZPlZfkoR+0ylAV5k6UNysH/eFeIbwplRqN6r07oC/Ch9RT3ppjIaEk3r69pKHD
# DATA qEoQP7nyDG0CgrjYqgR8J8HqDDMrvkNHHkOMx23dw++M8QY3EjJrYBEN4/VmsXjlB2UYC70HGdJ4L8oaEu+G5EuYfKnt6WW2qLRd
# DATA J3W/ytiGGJ9j0htMozlPoIuRwjqd/+dkn+bpiNBSkTYrwJzhXCS43d/uxjcLb1WjZ2Ac241vFd8qMCRMq2mgxzRvFsWDNXi4crP4
# DATA AztrNRhrKo+KVb/OR3NW4j4fAp08FaT+IfKVD1nK+1AHRn4IGEtvfRAdfwhbJijJIGb5w7jdn3zYjRE6ADrTWGxizWspoyyXGD28
# DATA 1DQ83jBF9+6N3TAsel8VDQeFCJZQDP6yFtyppgYoOTyV3nHXVEKQTCwYKgZRRIagzSicUPsR/Qm/wS3m7h6+QGwANyCn6aeIGVkT
# DATA V0sS6YVO9MZapP0G/iifeqqrZGxCTRmDwtu4VOEX3uodFQvt6eRQLPGfoypREEqjWmsSce0JAojGH4qJ7HWKQGO724BJMw53F42y
# DATA zU3VrSHkOkRhjRuCZ721u2cRp7i+XV/Zqu98uLm8vf3extbqh5ju5UPeNltviX3zQ/HAan19Z2354YfLm2t0bfnxzjsbW2t/swxp
# DATA kYpuoVyZ6kyx8be7491B81YYXqwDs4WKxm68u928+ZaodZYo8+EPimEpVTjIasbuXnT8V0YnTQiotN97oU0DWeUXAJZHvN7kv6KM
# DATA W5Vy82Z1fh6GLp7/cbV5q0rfmrd+nBjDH2e3/tni3m6jsVB+q3mzEZTnxb8/Lv9f0lqUeE9CenUO2+N2BwKsEZhH/RLrCZ8EBal5
# DATA EeIjJiHIbYJJ6bdxMd1eCsjH0brxSi1YXHo9S2RVAt0qHxcDztkZU9R3O54Qknsl2DmMlMLWUt2RphI8RwirHd0qKgDDx/KgraWW
# DATA Jz9xFJZfKXPvhHTD8AZAjsjGwiX5/ZQPt31A7J20lCNKi/1UCtoCv0VG8OBoOgHv4+AhvoIY9CVo50Cwowk2GLwnyElA/GxPCHg+
# DATA mLQPDNP7aBj3+Kisoz1J5NmqP1pfXoGUU1v1zY3ttZ2NrfcpL/BkctQezCvUm7Jqrms/S8VGE3Q+7/wG2lTNyWcU36o/rC9v11W0
# DATA pzTrsdNKQSueQpmISex0lQMhlUz3wKV2HmucP9EVn85Lz6B5mou3lFtHC103aieul/6p4QRPOGVx7SRc7sA+BGoRcOCAgBTAR30y
# DATA 6HL1t1CiLUHmdlFueYUNhFUQyMsduBZ6YnTDx4IKy8sHnBdbT4F5jghP6U3D8ZO9dwrKycNImQFC2DiKR8NBHCVOoHydZKKlu/fY
# DATA kwSOmGquYfsTj4NVXD9xqQnEkbfRTKBgk6iMbVjl1gXUy8tQjFgK2EcshlE92geo1NKUXHBqFU/w1s++Ig6ZP9ntCp4u/wE+2T5w
# DATA ojXHdp3dcXsfbC29GMvD1JqJh0ZiR5epqa0nL9NxzusAfQEvdCvsi68xQ5JPknhTTZkJUyDyj4o1KGLLxb/Ft8TwmCXP6MS79a1t
# DATA ITUo5dsYz92TqWDdhaP2CBBVuTwJeg6ZvDRK0uC4AC8BnS7eef3OG7fv3XmdLBlwVexEWORl2sJjR026FRQWSkWxDgp3gjKuDipX
# DATA h81a7jTVTIuN/9jl9elGTfg4BVCYNX4cIIzLGbBz71qrGHGlJapurmHY3oFEhExVLP8bq9dC5PcTTf7Fa9bFA45l8LCyJ8WFKBWU
# DATA 0sjPHz9eW+VXUbzArzlX1l8/rm/vpLcrFpdGphtKS0bMH4ldR/7iJLcKCrg6w/uNHSA8TmBzBu62+G2byESfs3RP+RXij9e3l9+u
# DATA tzaXd94JrRbls2vKhxNWzaRXnx4zRUl6sAxoVrqG2mMXDUs/nw6IZRCJKqqEairXkmlUpL43FpqO0o+CRdEsZ6YHV28Uia8vb262
# DATA 6CiFYrUP4ws8nWsB9YThs0x9klLUWH0zQihAD2GrXP9W11qDI8Q+IHye3LtzKjUNrGFIdkkqAhAml/IAGQCyzEboadC73l7KJKJH
# DATA a9vba+sP5ADwrgxaCsB8PWp3KoPoKRen4H9LAXvdlqT7dSU+bAvJA6Wxbu8ARL+ix3csne5LQnwnpWuVqj91ULxlQUBTBXPhFhN5
# DATA DHiGDKkvNhEE2cVYIYM3JOAguAdiqLaeOXBeQdQxdmQXnIQxAQvhk2F/ehSBI3DDchFU3pENfJ1UUfgNkjdRib19r3KlYCwBfJKZ
# DATA M+VxggtSRkLQRHT9SjhgA4vJW7pSoCTduGVj5UZeDYtCKllqFpuGpkctQzF7xyM4eIV7vYEJ8UiAcMxsihrwsZqskt2rWxAnIO4D
# DATA qzqd83kvmF4GsFU0ZEOavuhNi965qtajjcfrO1Dx2w/XVnY8ydC4eMdwh7Mn9V6yVh+l21uLRAQ2KpBDgnp300ta5adIS6Ce8iKs
# DATA IPbpq5JcCj7t6CIoZqXXRTgCdrKsojn3onmfeOo4YbgsJAhRE8s/T5OArwC4G3VbvJHixtCdHo3igrRHF1NRLThguzAD8xWUBOKI
# DATA D4QNuYqDAvEX1BtIt06JbuFi4TqAFEnA27gHigkT41YFwHDwS1C+j6Z3o2sUXeHrFzqCUEQsvmSODtxCHUeiUQDeAVUPB2X2TNgd
# DATA 8DWEpbXhePNjXfhIV0dezAccsFHi4HN3ahOpIzW2QBIqo0T4EYYIkv26wtAIy+XB8Kn4wq25cEljGqnUEuShAAFShAQLOvnJMQuM
# DATA huRiaIAAABcwz/rAsY5V3lPBC3FTe1PSHcR0trvBBLBjaFuN2mLLxuFWOqBUEVMlHkjfODPSEFiippRNX0rAlNiaVJeHUem4DC09
# DATA mmCvmYKZvMYjLvaByJQbs8Q1btjtpeBHNVsAqgV3Fn54T2GWH2qbAutGCcd4d4wQO6gPAvf8sFn8M5KbZMqGpIykfDRRI1VVMdmt
# DATA Vk+s2FZLNKG/T7ZlM2JZXKykk516RB9x9BvmOUdVhyIX1pV0hDfOEWaZ7r5nFNZ+EnG7E6oJa1iyyuN3nfgEHbJO+tJuss1o0K65
# DATA rXYt7pxP3vF278nQLoaeBSEAvLQpwokN/4Gym9NTgrXK1vjhJyzCW9/Yaa2ti4P4Q/AG01VLNRGV3Aj5twemI/GEHhZw6GKCkWpK
# DATA cAMwz8Oz48UU7hw40/syTskDJg4sUU7CByAzRuwKPJ2kfSCQ0yL1t27IlhiSMAOUOKnfGHEwUIoiLlSHvaU7kH4EHs/nuuVXd7iD
# DATA mrraCiFUhf3DqXHDXPyDz0PxXU+A07DsWWA6ttwQ1SI1fBE1XaMvS3KpayBPJ3K20sfEEUaxRcvvGhLikGMBFOE4MrlOHvABsLh8
# DATA cwNFN4S4jiFd/hniWRJl2nFAGOYoxmwa4QFMBjzSAc+IPwrK+l0zkGABFI+vLy2kxKnAOxz3hjXWZPwk+2LUBIXu1Le2Hm/uWJxJ
# DATA NRl7Jkoh2HEhQVVVOwAp3EwsYBKe6IqZ1IC7q84daA87ANVM6ACMzw6Q9DdNBUxZxsURB6fQnJ8a21UyvJqZaOewPUhyT9QZIwEg
# DATA sgeZEEBh3O4QJo6Xw8ibqDM1GGdaMFeWXLe5Cg4C9x9vv5/w/zz2BVKR93CymxVAvDwU4lvv55G5AqnfRd9k+EpZxT9pLp3pHTFc
# DATA ncmnk3yUzUXfImdDmg7izIqW1CZ30Z1Nh6qq4GJ5vpAoS8aRQ8jsB+N2N8qxt6dzeGQ4Xk4luoZKCHP8qaNCohg+bXV7MeKWWVBL
# DATA iY5ACKFsJ7ILqJBI66g9EMV1yeaFxDqzH5vLD+qtR2sPttDFBLuztmXxhNQ1AD9TVgDd+k7pn73Jc++csxePoQ70xXCnxOck995a
# DATA xt7rfVmzTNy41c90r64LixwOg5D1z+7YJTYsuwBn1/pRxq51ofnPv2MoRzZX/qKNAgLqKMxez0PVZD3G5Fa1sK31dXpUzFhEY0xc
# DATA vZu9Jj0R205+jVSKTVGlEBZjJlIh69TKCPMGYIAGgKEJzXFgSdl+LaR4T4EYatUWFahuMPrSo/YzUIIBDcADrnoOX7oPyh9UyqXW
# DATA xyB1sKtosa/E0ilkyorGXD9c6HVDyWjFJRAd1H5iaZcsRw8fsRUuiVVlEd4MwUwcF7d2WiqCiOWlWjLUac7v7ql2lpyiuufBcVjm
# DATA k0+5eXL73ukuP+iL6roACacscavDTqCJDIYCgFpbWIBJtmSFSwoIV34ivBBrvvQm5mzKxeqMA2ZyG8tzdiSjfwLEAPQjzPTSRFDr
# DATA MrgHOmopGdNWyEmlRbfAVmcccfQTSiSzmSVF5yESig74M9YL5LZhN8R8CyJJ3Xa7gKX4WUBDHYOajOokfhc9AklqhCEuGrl2a+bw
# DATA 6Z1LwX0bU2iIGkX/se+KRVc1+lp+lWOg29L0ySFXIvG+lOR75eeIlxLffJuHEsNehieTY5QnwlWljSfA1sbKwzXdt2T6VdpxpaoS
# DATA cW3AJzRsZswm+kNwwTSXaeXimjSVC+p7078TOrLRTUr64pcJjsGhAAao2xvUjDdX6++uP374EO+AXCDXH+WbUj99IsTriwsLfhk8
# DATA Y1mvbDzafFjfwZ3fXtr56EFDy0h5QmdKv2Ac1eUknN6+yQT95MQB8gQTMHuIZLi8+C5FkEsJVrjeNzbrvN69AgdzJgPUo+nBA8qx
# DATA xixryzShz8xUq/uxfzwHrRSQEdQN3ltwE9dgPoAWaTe5n6Sut9dPEng9oXNnccouxB6aNiY1rM0w9vZiRke3DyvQhKZeSXeLRsYk
# DATA BOfxKt2gxiTBAT5PV4hBAZ0KNEBPP2qLFgKc2d54+DSG5MSstQDoGaCASdQ/rvi5ZZo6JPXAn34zl5UlXXCzyMNjiRHDZUx9NdON
# DATA xFpFDFvP3ik5tMigzZfLpmYQajG7TuwyWhHt3SmZx2k6HnPkIbyjzYIXDBEtphXr1SXfvMk5L8P2E9F5dHOoqpfYtZyda1STtNsN
# DATA P5g8yCpcM/GQC8JmyFg0KKem2a8jzz2QbMoNlSMD88MEtZGdGRM5tlqF3mAQ+YJy8TrGiTLcAblKS0dr14bLOKAIWF5KgpBbgDku
# DATA SA4M6C2P3OIV3V2Ebd1OB2db1FZATCkYGxIujPvr94uZWjGvwC7zkEHFQtRa20jRMtnjl7m7WcNsUZ2nUcnTDc/lM/QZwLJKwc2W
# DATA P8BVV3XhFnP9D/F8aW1oSksvfR2SZ2+600JX/pJxEtexFOhoUko9ml9e65yidpnFXv2G7Fm6XEtD8VL6zEta2rMamNq4WeiCl+qA
# DATA cmyiWQd3HjnbLsPOVxW4T6zX36tvORW9GmwMIoWpi4LGz4aio+0+8ON4ur/f6/TQsQvi+mSMIoRogdYBRqUtDnCHvRhBbRKh6CZQ
# DATA l8nxGF1B4VFKmIVqfh7GxG7BdDXABcpAuSxWy3iFS2+mhoC/PLJXNsJXzjNDSrkZSnfl+UoHJp8iXbq+am2768/KrMffp0sp4lMl
# DATA ke9H/Z6m6k6o5P0OMKVUNfxMnf33o5o3tfJ/Lir4XDLuVSrkZzgvQcC59dCF1PCZBHxVyndD734Zjburt07b0V/a7ywXNnmGzro3
# DATA 2B/6NPMcVpoFF64jkQgBKHcZ8eEF9dxw3zQh+LTrM0iueCWKc2wFa89nk/AVK85bfhu9odYkKjuo5lTHoaZJq9h5yKIuMV9Wq2Nr
# DATA 7F0J3cCA9GvGSPv3b4pSc7NGGyACGxs7HI9jcVH9BAtif7Vx39onTRwCDGJura2/vdF6WyxwLg8ou5gaT+IpoL6+s/W+WQIStuPA
# DATA 5UwT7ekwSTqHw9yFzv/2+rRzMBjEp3tu5oo4+zeduIdy+3x6/ivMy/UR/LQ8GFLORTIlYC0DZiKX4pmU20IAgPaVZVi6oytXhTcx
# DATA orAGUYV5Qn5maqyRllldjd99e+0P01TVGmRAmxKRflKeRs/0roYJaBAvUAvEj4Sk3KHpdX/hYJ4jRev+jXdlYho9TSfq62mVE9uc
# DATA yAJPVYiHeIXv+Rfw6e7ghgoBSG+HL6u0sTElOhT8SB+FvPUWL+TqIxcmHJC26sur74cXacqFjmWXOJ5ZDvZMBWpyNKt8paZn75KO
# DATA TiZIg6d2ZFOJKBsQCtSdWSejS1f/anCftMpQH6XYRVz8o/YxHLcw41I7GESAGz+iLDE6z1JlbqZ2VtEzD2jNT1dSRSOfkmSghF0s
# DATA Lp0Nfkfc+Z81M7ZyrEFWuSrk6oQ8c5+ffX3+64B2UtlqSgeTj+/qE8xeW0hWJWPrMqyYEuDRz41N4+D3xZZT6dldrrCE/NN+IYJm
# DATA bI7Wo7XtR8s7K++ELzPLnFgJJvlfz36XzJb6BWZKhXR6v6QUguGMSZ15XMtj8pwl6jlm12whz190qs6H6vVkO0k6/WSnIirOLN7N
# DATA nuPkfzDS6LgOm7PT6WT7F/gtA3aiEQiJM3MUeVt9miIuX8Kwk6mN+k6N4K8iShofPQhDBoIIA9Swd4O9Y4oxHQ17g0kl2BSDAIHE
# DATA wSYqWuYH0QQO2Z5SWdkA0anDEp5vRB1BZziCvGZK0dnttQ8Gw3jS64AKczKk/aUj06JfymSfYo9vmRD2+dWgxnKYafq6NC9KkD/5
# DATA NnPNhMOhN6Vc4fUpPO2bVMYmk5bNXSU9J2gZFdc0KRiAv/3+9k79UWtzeeUnkDFFejaJg+Dm450wq6fevKnGGljBnWfTXgaDLhGA
# DATA Y6R//W5WTTj+szK2GtuUTNjKp16vwupS6j0eODfgzUmEfjn/kFwSFBynpOL9qBeLQTiwwX8SKqXUp1UOmEHv2TbiLxbMHJeVnUNK
# DATA iXjwqPdsbVCyEmBW8CXkVfSqTA+AwACtCb4am8oZ0AaCtYdXnOviInaDAUWDl4J2t8vrPZ6ORKswEkS9WPS8A+gtfDot3E3YJD1l
# DATA K/go0fYCxtxzW2hIOH9owZ9WtGjmHSB2eCTKFMWwqjNhXrUWISESjPrHMpZMLIESYog5b+0Nu8c2rgY+pE6cHntENOi2JK5gAZ5K
# DATA e4jAFAvhCkFolgEQQ2bElICKHiWlpwALYrGEEIuIthDmrfphNDiYSIkbjFnQb9ffFF/Xb8e+3j9FwzSJGFiGNeSHOHlp9GcGxmcT
# DATA lQkHoMUzwm3IgzzvM0UjrACIpu1x1GK0AGwN95bxEUxQYoJIEP/cR0BiPPlgDcV0yy7ue0h5dxZug4AlzVvh2xtb99dWV+vr4WkO
# DATA Fa88XchspOCj+aC+Q962eIfUzJAvluSIMNserhu2BJhmNG7sC+cPkc1RP6UjiEHwKYTzoOSm0P75VD/brNYoLTYUTVZYp8zm1bb0
# DATA IEptqERnTGkPvdmU8E7z2bjghJ8Ip8Ol7y6CLH1MsXpEP6dvC5cfRiI4jua9eGsolPwla7fckSkK9lK074k8ztmyzY3tl21aHzmy
# DATA ojCDCbUggWOSczeamSTG5RG2tArztHjbzrg9iPejcbkOmxvFCrL6jd8WlFHpxYI59iZaNbcQ/AhOLQX9DKosbZDcKyNmxvk0EBBp
# DATA 9nDfQdhPpy3FTHcMQ4SFkiUiHI7PhPFCXwEXCMQ7wbh4xiXbip70UL1w+n0vWR9hYktfkjhx8c23OxRP+V+TKpfu3vsvRJQwYx4M
# DATA Bx0a9l3QpubUHP8PDWrItjRJjLZiheQl3a5mfrJfutTekErkJBZek/d/BvK21bjfE2GbNJ2wzVwFHafL1Nbh4I51OADT3dsbj9dX
# DATA 3cPBd6oWtRr0Q/LgUQogWE6mbynpe+6IfSpLjaT7dAldkjuPxlh0hy0hDwI8nHXGNO8DT/A/QGoV6ZhD05T0moenFCKg8YqC6kMS
# DATA Nq77sQCdl33WTvc+/izMDltmTMHtjZWf1E0qN8uzPEbR48ZUPk2kAopcdEpSDUOY6/hQ1VusBLq+ZzomsKIK/7T2h5gsCBOs9sAf
# DATA npNrAh21WiDFtFqhzHo8jtGRQ6w//F5ZHh9MAcZwE++oTFtgIW0JGajTahWNNyE/WavNrxS0iyM6b26iBpyBhvGXOJ8NR5N55bIp
# DATA LTfewsydtnM4BGTjGoEco3ionSYdZAOESZdBp2IoyhIJE5+VoSXNzG7IOMjMh0h5Xnwz7X6/vRf1M+6jmS27CvAGTS8A1aYZ9xm9
# DATA N+MJxqXkRnAwKz+Lf+BpqX+CUFXcTKNpj22sCy665Da6+dafwVl8a0r5bsithNa2gq2GXCFAKzqpgqioYofC6jiguTTzBr5F5g38
# DATA KgaMv+Hs8HecCf6Ooy7R0f31EgWZOJMAvO9WxcFP+J1Hmn/xqGZXkqBOC9LNhnB1q85VAa8IXSxia+qyihV0WJXDll2YucYyStT4
# DATA E3gRf/a6em58qPSkl3aLKs79xfXn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/15/rz/Xn+nP9uf5cf64/
# DATA 15/rz/Xn+nP9uf5cf64/15/rz/Xn+iM//xutmbUvAHgPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
