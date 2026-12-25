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
HELPER_BUNDLE_SHA256='0d7a0b577fd58a0d3f529a42533521734e196ce8a87954470411d54dbcfe8a4e'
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
  --panel-ip IP[/CIDR]      Ограничить служебный TCP-порт и ping адресом панели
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
            [[ -n $PANEL_IP ]] || PANEL_IP=$(ask 'IP/CIDR панели для служебного TCP-порта и ping (Enter — внешний firewall)')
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
certbot_version() {
    python3 -I -c 'import sys; print("5.12.0" if sys.version_info >= (3, 11) else "5.11.0")'
}
certbot_ready() {
    local binary=$1 version=$2 plugins actual
    [[ -x $binary ]] || return 1
    actual=$("$binary" --version 2>/dev/null) || return 1
    [[ $actual == "certbot $version" ]] || return 1
    plugins=$("$binary" plugins --authenticators --config-dir "$ACME_ROOT/config" --work-dir "$ACME_ROOT/work" --logs-dir "$ACME_ROOT/logs" 2>/dev/null) || return 1
    grep -Fxq '* dns-gcore' <<< "$plugins" && grep -Fxq '* dns-cloudflare' <<< "$plugins"
}
install_certbot_tools() {
    "$1" -I -m pip install --disable-pip-version-check --only-binary=:all: --no-deps --require-hashes -r /dev/stdin <<'TOOLS'
pip==26.3.1 --hash=sha256:5a08f47025d7d2502ca1434017098ba9ad26ab253cbfde8065aa4accc0d22afb
setuptools==84.2.1 ; python_version < "3.12" --hash=sha256:ca140b45d5325a9478f880e351484f62fef15f336462e449ca0c03c873d589c2
TOOLS
}
prepare_certbot() {
    local version environment
    version=$(certbot_version) || return 1
    environment="$ROOT/tools/certbot-$version"
    if ! certbot_ready "$environment/bin/certbot" "$version"; then
        package_step 'Пакеты для ACME' update -o APT::Update::Error-Mode=any || return $?
        package_step 'Python venv и OpenSSL' install python3-venv openssl || return $?
        step 'Среда Certbot' python3 -m venv "$environment" || return $?
        step 'Инструменты установки Certbot' install_certbot_tools "$environment/bin/python" || return $?
        step 'Certbot и DNS-плагины' "$environment/bin/python" -I -m pip install --disable-pip-version-check --only-binary=:all: \
            "acme==$version" "certbot==$version" "certbot-dns-cloudflare==$version" certbot-dns-gcore==0.1.8 || return $?
        step 'Проверка зависимостей Certbot' "$environment/bin/python" -I -m pip check || return $?
        step 'Проверка Certbot и DNS-плагинов' certbot_ready "$environment/bin/certbot" "$version" || return $?
    fi
    CERTBOT="$environment/bin/certbot"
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
        prepare_certbot || return $?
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
    install -d -m 0700 "$ACME_ROOT"
    if [[ $TLS_METHOD != existing ]]; then
        if [[ -z $CERTBOT ]]; then
            local version
            version=$(certbot_version) || return 1
            CERTBOT="$ROOT/tools/certbot-$version/bin/certbot"
            if ! certbot_ready "$CERTBOT" "$version"; then
                CERTBOT="$ROOT/tools/certbot/bin/certbot"
                [[ -x $CERTBOT ]] || return 1
            fi
        fi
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
    local api_port
    api_port=$(get apiPort) || return $?
    local -a control_options=(--api-port "$api_port")
    if [[ $https_port != 0 || ( -n $NODE_SITE_MODE && ( -f /etc/ufw/applications.d/remnacust-node-site || -f /etc/remnacust-node-firewall/state.json ) ) ]]; then
        python3 -I "$HELPER_ROOT/node_firewall.py" site --https-port "$https_port" "${site_options[@]}" || return $?
    fi
    command -v nft >/dev/null || package_step 'Сетевая защита ноды' install --no-install-recommends nftables || return $?
    python3 -I "$HELPER_ROOT/node_firewall.py" apply --panel "$PANEL_IP" --https-port "$https_port" --owner-root "$ROOT" "${control_options[@]}" "${site_options[@]}" || return $?
    info "Служебный TCP-порт $api_port и ping разрешены с $PANEL_IP."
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
        if [[ $COMPONENT == panel ]]; then compare_options=(--state "$STATE" --environment-source "$WORK/compose.environment.json"); fi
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
# DATA H4sIAAAAAAAC/+y9a3MjyXUgqs/1K2oohQHMgGi8QbJFjTls9gytbrJNsmc05tDYQlWBLDWAglEA2VSbEX7s3nsjvHH9C/Y+4v4B
# DATA 22tda722/Be6/9GeV76qCiRnZI1j12pbQwCVlXny5MnzzpMvDvcPjk4PfvDb/NeEf/1ul/7CP/dvq9lutfvqN/m9P+h1f+A3f/A9
# DATA /Ftly2ABQ/7g3+e/z49e+3vPnx+cHPufHxwdnOy98F+9/uzF4b7/ginD+zJeZEk68zt1f9v/g2C2Cha3frvZ7nnefjq/XSSXV0u/
# DATA ul+j3/yTeDoLboLr2P/x1XI5z3aePLlMllerUSNMp08W6ulPvIPreHGbzmI/yfx5vJgmy2Uc+cvUD6FTP5hFfpRky0UyWi1jH9qO
# DATA gmUyxYdJnHnp2F9ewYuTJIxnWexHabiaxrNl3YfmfngVzC6T2aWfLLH3Wbr0g8kkvYmjhuf58u/VIg6mo0nseWdXsU9oGI/jRep/
# DATA Hs/iRTDxX61G0L3/QoaAjgJ/vIjjOkE4icdLPfw4XXhZOl7eBIuYQE+XV/HCf5PMoswHWG/SxZus7mfzOEzGSQjA3PpRnCWXM54y
# DATA dLJaxF6YpoAJmCdg+waQBnOMYbDpdDVLlrd+MuMfAhgROp3FS+zXz+IFoMdX4zd4QgJahrD50zRb+iUAzhdBuER4GEIfnyq4PIBr
# DATA GbyB5jfBrX+brhY0+yidIsTZleqJkB0TZNRJw/c/uwWoZ8tFkC3rHr5YjlIeL5kt41nEeLgE2grge5wfzyuMBzhEqkDKJBQHMJn0
# DATA chFMNzehoykCjjhFEgCiCxJohd2ZZUK8YCfJMvNXgMMMEPfVVQyYj3GhgjfYK76iEVfHR/jqIgZCWSCBwVACZB3JzJsvYGqAgeMH
# DATA Jm0vvoF1eRUscebeFe4fxKiFcWs38CYowOdXBT+LSyZJ6GHqJ2PsEugpu6rV9RAwhzBOrvHl1SLELiMgqgUQ18y/jJe0c+hF7wYW
# DATA BL5ar2Iba9X18PA6INIH2EKGDjuZAZ3eeASnLBBsBIRTd/dmlt7ofqMU+8ywZ8Avrsmz+Dqe4L7I+BUc4j6aglGWcbhkCiLmlHm8
# DATA mW6AbJcxsCS/2qr5QQaLvqS9zCwsnTnTYSir7RrMBJbbQwiJ5yiGcHOVhFf+JSAxI/An8SWAQ6wsI4YpvKxuLZ0HfT6hDRkl41tn
# DATA PJjqHuxl2DgRMtgRTG8MCAQ0RkBuswjJDemVaLWiKSNhtHjJFCZ+HSMTzICkItxY0H4ZL2YBM1C9VXBUWYs6rjJ8v/UUPdwkQJtz
# DATA 4I0RjgT8FCCaAtlfB8kkAHZJ+4a5R2StTOolszBdzFNgX7gBXgazW7tBgVbxf1dxsIDND9sA0OLF0MFqEVzC1xGjZhFnq8kSJ25x
# DATA Ruj8C2DlMKF6jiOavQ2QR7ieLovM6ryA3C0g6dYfw6x4nXCOo3S1bGhxsEYOsKxCHL+hJeG1TGBAwTFNZhIvCXDCNXcQhLAtMtwU
# DATA 2EaxbSRNGNbHCQFkkzjIWHJlnr01l6nVVeNbyCzNaRzhA+vFMoeIhxCZrYCaEZOEpthMywaDqSEz5OAJYFpKwfIcIsv9k1UCeKZn
# DATA vHRINsimc2ILIEHCTSLFTCx2NHYBUfhdrGYzwe1CYcajbcGvAJPgzgGWM2wDJAuULMuwYulZXLc6rIsXSDPAEa9XgjTP3dVlsxfX
# DATA VJDAwHv3AY+7fOankwimLiIa9AlYE5QF0P7+9UTKopGzK94l3BwEU5A5MgXgSqdzbOdnyRSWauFfpsEkI4wAVSQZzBQgg7eBYRhI
# DATA SFXSiJY5KJhevWD1Sr5fBZnHBIsbGNn8+heFWaq9A6/RiLiKKxD+KKqMNifkDUwoTFASwEsZi37gjcmS2BhyIWSu0IPFX9XuY6yH
# DATA rEmNU9T9sNODk5en/t7RM3//+OjZ4dnh8dGp5zUb/jPgtDPuGJptnFlcfoOFPS2xml1Hze/BDYi9aR15A9hxBuI+DgB+LXY2JwmI
# DATA /0lwI+ItmM9pf+ZUSE+pkLhLYbGzeJogOlYhbqxpkL0R0GNQbIm125AjM9YjEhenLSj4jngNiDl6CnLfPwhgKGnC6m8UwZam1c78
# DATA DRB5G9BqQ16Isw1C/QauGqgAIIY2iMWOUBJFCezwFcwflYR0cRnMkl8ECuFnqb/BAhG6YMgYScoYGC9A0KG6FgVzUuXxyxxkh1oI
# DATA fMdDeQcMPbsiHkEMiEWHEvBGNNcFu4BxliDCzJEvzLz4LWjF9B4zEEsOEXCACtmxgQBubfANgckD2TZJkMHjKwg8f9oYBSycNmhg
# DATA uxVpABshSPEFtMBfNgQRcSLggmib6RFloa3OqW9PFBl5LAgGJjsPLkE4F3EcEYGQwsVmB4goFgsinDwbczfpahKx0opaTwRsPlwC
# DATA yQIUSntJ4OskUdoCLMwYV4J0EyE1pHLYn9jCrA9sgrofvw1jWOT4bRyulmLD4a72kKGBBoXkI+oTi19Qua8DVopxvV7JPJEIQCWZ
# DATA rIAtak7hOZyiSpNNjQy22QboykrCa9VHRA3zftYPUXCi7gCqCxg8pJXTUqFddQ0sBWVlBnbDZCLrABi6jvOEjvsTdzrSztyaAHGE
# DATA eIaDS8cekj32qgyHdKFVeTYLUPmKxa4i804ZkwGpjtDnIl1dXgH/1xgVkczrDTLAB9Ntlo1jkdisxIohzfADXliS6VGuY+6efhgH
# DATA IMMB1/NJcAusYm+Ok1okuEwvSEs+SsHsBJah1If47RKJg+ZLVoMsXMDjzZCfEL6ho2kyg29AYtcJSWdvHAdLbT6haq9Hht0dWGMb
# DATA UpvR+FrF95awQCzYBUfBUtQLmjbI1wUaprckdxTH8atCrEIX9iTkhUTsPVFxImWBKbaaEYtknFIf1K9hx0qQMKRXYCihHEpA1PKy
# DATA +MoRYtj24RjtPmsdQI5mZBUEMGxGPJMmiSpbQNIF1nlOzNjIl8CD3bqqs1nNGIeFQXOSmQv1NI3jZcbjhwt4umAFp9XwT1mN2wdN
# DATA SKT5hqXZbbDx7bAhFvhoVwNng8dTh7eTE4O3o71JaRskSxRDx6Ofx8S1sXuzq2bpbFPUMtVpYDHb02WADCvyDxW6zMsWCnkfMhNO
# DATA 6BnYhEmYBBMvUz1EqESwVhbglkwvQcah+iwNMn+URrCP0qLdogfKlJbOOEDs43YPV6jAick2RSRMwPpegamEOmssBmBGthvsC7J+
# DATA gmkK7SwLDCdN/FTYiupCrc/pbYbr+yIZLQJkZBssDYUTG6VB9qYWGSJLPS1LqRWSECh96SQWiq8GNUSdvB0pFMxgUYAfyNoAdwvf
# DATA BJfM2F8GPwcU7AOTSmfatcd6pPAiowLAANTcs5rT3h7VWHkHKp+xXsXsVJkBGmDxtwEiC+PilgcyA32aRVjgF8mGlouBAw1CtxU5
# DATA lBWEiDIgSH4YkwfxANS8523koNgQosGtlsKgbwEuIVTYGNgUNTNgOIDMUL3kVd+A+R9PkLHPImAeGa0xowZUUZByCgfKOhRjDVeA
# DATA G3vVBMngtoZSmCfIDNulCrDJsjprIjh8MokXTIds34GealyE3A72kNmyvNeAASzNe9gnbm6hz/0UWEM2T9kTwgzGYSSJ2yORlKBo
# DATA MvHyxuUsjpXTkVT3ZYwYhs06mQjpjBlKM1NizjUCi8xaazByaKW2W4cnyuRO2AQOOV+Sp4R8o+kEmqVo02lNwfFsLEEti5nM1Y5T
# DATA 3VYyL79ZCaU8kcnmfLWYY8/LNGWFWx6gTWvcOOgMVR45RbnKdWIpmYBVoAhEJpvcLsi4Jz3zsrspGVqY1XMkz7cBboq6X7aOnhb4
# DATA lvqgjTJ/nExIj8rSEOV4xJtVVpMfirtT0M7+xTi/tdhrHYHwErRxmOF2FkzZL+JNktkb5NmrkUaN0gW07r/Wiy9Oj7qnhOgIffbL
# DATA ZIq6RxQsA+UlEcOUTFgmhTFYqGApLW/ieMZI9mwYLI89YDdz0MvbowyrROMOBWk1X3lSF5mHXtdFrDaBH6yWKQAs02PLqziyM5zH
# DATA w90HibtN8xxPOzGzYKpn1W74nwUZcKRX2vhAY3EPrD/26vqXFCuIStQlIkb1WKls6EdAGVPw+L5SvlBEM4UkYAbXKZsnSnNjeloi
# DATA +XmWHwKbT+Ol8quo8eO3aN8kqKUGoCmgA4P80avZJJkm2IfrJ1Y8pWjdiQkK5gno6rweyv+FNpGxFcksle/kP7XAIdnHnl7piX1Z
# DATA M/IzkkBBQQcfsmWyBJuANW/TeX5+IKZn6Q2YwJfs/F54sibo5w0SDgRoRzHui+tgwlI5Mygd3brWHyzv12BSokqMtk2d0CJaPxuv
# DATA DlCZiSGACYvhF1aktd1qO4xA3E1QIwpkJVTojiC8QT+ThInQjwAkQ2EcBY0o6LnBxUeTaQrLUiQY5r4YorwKrsVPOWVjzdVdwXqY
# DATA rDJYhgnbFQAX8XHlD6XoC3I64IfJhPkttjP+T2TG4hiy6FSFadADeEu48BT9Z3mDAbejNunItYLcapGwTiZygTHsiflHDEuvG1EG
# DATA SZurlXaKO0DmFs2TqfrTVYZCDlfGxgRsCFqgUXwVTMZ12d30E/saEnTTsjcQQanTNqa50dQBEVfJiFwYgHbaMMqQZy8Yh8486lFP
# DATA I47MxIFyMvFHJ+ST5/W6SuYseODNBsa+FdbEpQG9M7mHySJcTVHvR43eCW8jhaCGLj7P2KFQYi4wb/RW+v4pKYjiJHWj2E/R00Ii
# DATA pNX0kLAoqgAIx8BbFixuAbxOAzkIRsLw/dccNGLj+4S36nNEzR7Ip819Avga1Ufo8wVtxKPUWTYUnUAcI5TLoNlGWsyjhjQex+wB
# DATA gOGuZukkvUTxARZkQCEGgx/L7QPb3R+vJiC9J0QxMNlL2RfSHg0fULpaLSV0vjp8dWwxjOUC7H7oMwLjlcM97ab/DFAwHcHrre3t
# DATA Pu4mT/m/ycWqiEMRaYzuIEZR6CABhkQpruagg8O8sYgbuByyzlHWANGAU5VoICwXWQ9A9KMEJEd+EAdjvhrNd90iHJqxX0Vrj9HO
# DATA bBSU1EWYEKkIIy4RikS8KJtRbQU9NL81WQCyUy8LJ0EypZlQgH4pgorEl2/SFADBjrPdNqnIBmQNHH6OZ8hVyWAEVo6qtq3Qki5S
# DATA 521O3DRZMI3Bbq0IMmVmGpuFJfPKsQlr1234Zr9+qZJJ9tlhZqSOrGwu20RNSiRyJXMUGBYoOn6acDQNEQfbJFlNy1nzLJuDWZ+u
# DATA sgnluniWmwp+kRgP0nSMXnhJibnXmfXUexPHc1wt9F7jZuXfmbFopc9Vk1Dhmd166CVRCsm1jrhEYqdjMGmhlG5hPAMTqGAyiu4B
# DATA QPAXjMBCDTn6BuhRPrWnBMYlbRww1Ez8YI2PC1qlylPt+rn1MnIKBA5CCRlIUbNUPqP4MUi1lwRVB09tAeyHAv+w++bzFJndwrgB
# DATA JcmAw0uo2o5j1H97Npm9VJqc6MCSR1VCb7b3vqCUim6Rd3tpqzoRrdB5SbwryuVl06tiDLGnFQK1qN0yWpWgVSyBl7HkZxjBteN5
# DATA QY2UVPbnoVgPAVG3luuwlBQJzYIkLxGPDdABu38wtHiNuScRZhR43ug7jUEZYCZMWWYq8B6wJTFTPrcV3HgDpQKLlUeeIIE+k2wF
# DATA 8wCNHIVUXKyNNVtjAyYW1ljPxDkprZSYP7C1hbZoLX9aMVonMT70BUIbn2P0MBrQfJplcaaCsoGJalkv34AMZm83Bsp5Y9ftXZYT
# DATA 3ZoHeIAoQhkwWyKmuuIHBKktDMS4knwrsiXrsCyXwSKaYAQdtWX0bl/hdkCHOTkC4yhveHAEfpbm7Ccbb8rKNArZTXDL3kPLqwJq
# DATA PpgkCRIXy1erQ0mZoiysLAZgmSsLi4/YKRXV/ENL2F0F2T3BEMAM8RzWeTk84a0NizxFXIgfyBE9+VFszzGRO9tBagR/7QgsaTna
# DATA oL0EZKKQ1kxaOXnI2ZmnZbur8zB1MI4VniQqFsVzzOqbLVXg2nUScYIPaNczDt2QouMkKDmKCXFltwcAbET+dhWxVE4XVg+mGO1A
# DATA KaD95nU07NAkxTDxdTpZTSUPJFummHWEz5zwoBLfVrh35m0El5dIthhHTRSkBkU0+WXmZC4pMS2Qe8q9yaoUCUbOIgEAHEUnLfRf
# DATA kVRFbxTDZkeUiG/KRNjFOGWTA8NBMzKtypaPIubw/2pGxuMYBitOwTMbDzmMLfFNNNLId9URUE7floRHoF6IEHwOS1MqAV1XRokr
# DATA V8stZjWekVsZ8FhEfG+t+LICbFPYhkA3m5jhRtys1F+VGyyvgjAtzWIjDoHFiCDc12PlHNwkysE4AZlBehUF165uM9JVWZovvarx
# DATA GFtPS+iyVpckn2CW6Iw5r9z5lrxlvSLwo9WCvVqqZ+7MC4EvpVOO3BN9krdUpdMRl+GMTxbE/2ZzDLybBVrSM9bN6j7xcNbBQHqC
# DATA kMf9gImGt3GwYMep1STzLB+QUu/mLG+IkMF4J0xYah87d9ixQOCD0MeQCkYOxNhTcleErUp7szAjsUPKO/WMUnuft5Rlsr0InHzA
# DATA UIh2s9blVy9fb48R6z96vesqDkm6M8jdacqRdvHSwDbK0pkkcnBwWY2FdowdOUgyz3iatFJKFINZtiaVThTzddSMym4hjTBA/U8U
# DATA f9aphEYtzuhac/bySH6EtTAunSFUdpZiGWBKq1I5t2QMZsplwy7YNAyDjPQlNvswPI0xATTe8TfSkjzlrbXStKNykFnm6c2gbTVP
# DATA no6UqtYfscayZuOOxNahLcnrIGjm+AZ5vUGjAPRXL9Hyp63ClME4r7GCx9gy/l43QbJ8QcVWYd9/cKsSVMyPPDCtsDdeLdjHxivN
# DATA LlqtwYgK7ls25IP0lLMmLbRQMgUHawkCCt3NS9heVqDH+loy8SQnjrenzsAUMq6yZ4X3M/EoRLHxhtzWPM5vZeaU2aiWJCfLW2zJ
# DATA QzZp0QBJZl4IjNLypoLMB/1LC3ZrZllAPd6oRNtxwoE1b80GOHEU+huTiQsKbUapIuWv1oXWEULlCrRPxti2nJuJDqxcsXQT0c2Q
# DATA QjkOmzl2GWoe8dpdsCL/2TyOF5vLdBP/ciKUTn1T2KSzAMmMrWsOjsWUYsF4KokNl8XLXF/ZApOrmTOOiaHLckjsVicc0y4QB4dY
# DATA qNY2j+QUAerixPeBSCy3nAUWauTotrddA4nEJHCK2qdQvmmQ5J0gNPAuvQ1HOqAbufGFAhPTiTjooEYrB2XbBgFiSUzKmstWU1bm
# DATA qYkyKHSmj7fEM180Z1gKMknR9olhz9hJI5htYss81RjkXDAFaVj3UiRWeA4WbKSCOZmRUiqCqgO/JDgn3Js5A0E+WjTAYZNj9h8m
# DATA zKEyDu+hRpnMZF9xsqCaFrOS/GTrXpSuRsvxasL5+cYXDwuTTq4Zy+PgmlPsSSMIiDk+z+UQae1BixXKVrKSjNC8qPsbDqKcTGJv
# DATA eTsnfS3lDDIgLp1KA8QZTgLe/Ap23zXyVRR1JWf44vzgPk+CNkZAZ95M0kmuqQdG8EpByUsUv0XnNkknIuY5e8gBcDrMIidfEDDM
# DATA stEqXSnac5CrxbL6IHMct98yoMwbz8hyFMbRCjVaRhV6WPUADO5qRl2TDMdfYDxJ1SPPPGkBSGPk9mNnUyzJe9YpHpqL520ccu4K
# DATA m6GHxJvos0qRsTeYlR83hUmlUVZHygjjCN3ldcwBuEoXkqHtv4lvGbnM6hLTt2KthGBJniFTnXNmiqcfshIfgspHcwBE7uOVHK2h
# DATA Q2XZev0rdsBDb4uXrTBVL84LEwm+gY2+QlawmhEHFdXUObnBDMtTHBJPtKWcugfLhcEHZgLsiuF5cXoKhfpGMRnTbpQE6WaEqR54
# DATA UAtW73DsBJZmBSZpOy4VsxdrCwfjQJedlzKWw3hsgtm4NdkxljYehiu0ljJPh/VY9AVqKGsXSu7E2PYtYpeGLj1nLTG5Q/KJLbmm
# DATA VTTJMJrHyxUeclV6pcdWKyVtVEsdhS6EGamE8A202F9Iou0ajY/n7XqDFVLJQTeKbbvTk9No63YYHnhdLdXRMuMD1t4U8pt4CZ7Y
# DATA ZaGGaz1LOSRq6Xbw9pIOqnKwBJW4W3tn5ShSDkmx9uxgnFLXdMKV7aL0iOqkQ5YbJ8cva5K6Y0NvWTzrJl7MUAu8XBdqh9ndKcMa
# DATA NUNKwlZRFSLn1RxdspwlIHER2q9my2gsLKyJ6BODQlV1ISSvgBxNy8lDnaKI0OZL4CkNXxT4KCanxM1VPCsEaJBJxZOxTilQQb4I
# DATA +VjMSUEkp8zxOEtLUwMBLNdJOkF08ORWE05ZQ2a9TEPM7huLGDZZZUG4SLPM7oiSFe7ZB8wR1q6y0nrJ6WXHAks3Dp/CoZe1j0Id
# DATA qfPUMX3AG51VluiCn8uXXZ8s6+VTx8TupNGV9QfsmXghqoCgjdwgwIAmkGNEEasZBhcoEI1OQEkFEOsJcDVo+HsmrnEWs8Nyw/rN
# DATA hArw0NMittNPkLolT7jgPtQRl9GtyknhEwR8pI1y7WYxH3BZxErYmcBUwysHQk6OSexGojQqhYCjSCqAQKojcAHOnuCjXJgrxfY2
# DATA qMp8dMRO0radSk5egqcEKYds2M9WON+DeV1kSAelsHvsVVbZ2Xb2qI5msvsNn8jeI/XdRGY8xchTdT6X++agTwkWVEWAS1REOGnf
# DATA K6RKYAIZCx417fIZrEkNYVdSWZIITiKQA+p88ALY5jSVxJHyQVSMN1jKcRxkb+SiwSA3I80jh391DY0I6pRfy+SrSiQmvREw4D00
# DATA 2sByQmucLY4bNcFchnOjZpLkyEnirQEfOYQww7rEV8XDQTaSG+1xM88oDKdKE5DHtTQLwoxG2UtLXEI6e6FSv1TJixTPDSluaxM3
# DATA HzKRJDDM6QA4S8DTa0iZ8aIqGxFkILqiY76UbEYLp/qu3csk3HQdesSBhWeSlEOWo0pEwJgRxpHoUEiilAbtV1IpvGXh/sxv9Yh5
# DATA tvr5sZ+iPomO/hN9jJJMk8W1FlTmoIrlAubwlU77AAuN0APUrl37mVb4Tb7dQvkAC/FKT+KVKqLJaOYQF+oWARvSyZIhDmu4xXWG
# DATA F9CDtqkcCQsrdpnMtNFqKBM6MSdH+VmZCUM2m4Z/hOdHF2+IX3oWNm7oCFpmefm0U4UBCHQJEwY/qsECyGLKWTR2UpD4w4VV/giq
# DATA /xJM+QMHv9OFhXFtaysgeYC4hglyE0YaBjCQiHIZYwswSXA6nKEnZgS566dAQ/iUR66bpmweij5HuMh4vLFNQRgUns6cVDEDOWUH
# DATA 2KAHS88g+NbNbkAemznT86vqVGhuqYAn1ngncUUa8hjgUYLVVMQugWFp2zk1EjUGyuczbUTqcRJMaZ/6UCwoNinlX3ssnEonLFnt
# DATA zJ9yqVj5DAuStOhIAI0MOdKGOMQ9ncpISgnOWPYU2voq4qKzRo1rW4lEN40tojw2MVGUTE44RZxtlEC2eVm6jSVW12ZuBWzaKRUR
# DATA dMbiRAyrFfnIqI/pjBRqFIX6Txo+T3foWx2SPlBWhICPYjj5vLbCZsntMpFgyNCduRWqtk99WtWq3Hg1pWyVQI12FmVfZyvYYteS
# DATA sLIOfuNPIGBZNU1L3C7rdHmarUcqNcl0nU6mU7Lsozd1SqEABBD+xQFQIFu3tgFvBnmdDD0hJozWhURPXiHo4Ci3opXvFRKQrL2T
# DATA 5ndTXSlBkmotIVVzMNRK9lF6ki6NgRxuqVRmo7Y/9dhaR/K0Iw0yWbH4QRQAtFsNMieSGfsNTBYEnZvSZxxMfaDcmslxYxofxVoG
# DATA qq+moGJqG9qvqFDCPIAxWScd2BjXo3kyGldLu04TsQgpL8w9D7QU8GO7vJJdwkPtdDvGTyxkadUZKR7didkPgu6nAJ7Nrxx21UIH
# DATA xRdWShSp2pjRx2XAyEguVemWorcuPF2qjeOalis5r7D55MchLwAbqjVPK40cpBXPLTm9wLCYlOp9zhkgsNnHycxFoXsQxZxXRXoN
# DATA +Ih73eQYSeeedI6Fi2hb48YZS6yQ2xp0ABOi4gSWTkKeXyxTxoda+00/Ii1lvJR1oBMEQp4vwQpNCefOkZlHodCzUGjNqDAh9QbN
# DATA I4kzaybewzORik4JawPjZIH5H8k01oaDEWjCYaDrtfSiznyyhlkzNpeXB9ekyocrCfmZXjV2OzZ2PcmXAHDm2sRloND9ZvgCPivs
# DATA LtfZoh1vZj8ivvT2Ques1IlAjYksKI0IlQahB6Bp4lyK+5jlrA0N9UU+Mz12JKkMS3uhrfWvW0e0/D8BXYksyFTXrcDKQU65QhX5
# DATA Nxqgk4uL+ovnbTfIOzenYzaY1yiqpgT2vuCzV06Kv8odtMMWQcglHHJnokAwctqHAhItAzyNZieJWGf09mYhcMuAE5J1/Y5iyh15
# DATA 2kkdlvhAoEJPAJPKjn8gEO1ZYAk8WESIWLumDGXcBxpH1vFiVCYoiumUwbHTbJE/8150E23L5AZnT+cOC8ZyTpgtPi4AY+16YeJy
# DATA qqxkEdzaXegw0zVf+IgcI7lwDJKJTfQIEVMGB4Udz+VvKNkVteI9Je2kgSjOz9IboGUsGApEplJL4BUqkaT5zZpzQW60w5Gnijtl
# DATA lipbtBG10VCXo6J1rR+wL1hWhAuP0JjZikMEpGs5SHX3AbqEpYgKhgzUER0+O5gQxka37mkcS180Va72Zv4G+tjQPDJRmQ3W7O04
# DATA jY4E8Sh8mJDLLtlloVjdMpFV3CgTsrFizjcFY1C1ofwuVjSKfUzjxSXTjF1zirjauo3KWdGcwavyoGZ+cXaS0s2hG0I0CAp7rsh6
# DATA rQW2GQfnfGBqqm6A2TK4OQ0XV7n0HAPh8PdtBQ+xxRGd9GPHCQUewVoA1hyxIbCaRB55yox6haHKJF1R6j1rWKAqT1YIl5ymy58V
# DATA WBs+s6egiXUNTKjAePnnlMS+zFUblcNpWrzH4zEmOOWUZLGnkeOUGEqZiobJcTgdj8wdGEchT6ey16nNTsECMf08e3yzW7Ee8CK9
# DATA DSYSv0qt9DQ+a2Rg8R48uG70Cj1jrIGAuxtTupha3QRaCvds8nE9Xn3K3qTvFIzBg48rdINgUOtSmeqepZZLY8OoIxOhqLM0ApbC
# DATA WSx1kylIVY+DCW9ExMxCe67s0mQ4jklDorMTrVbDf0VjZ6ro2Yw9hOliQyXB5BRE3E3a20p58GUHYVzBbJVGc6qXqMcwEh26YmHj
# DATA yU5bZaYynkn+VwkDAibsQxtqXf5NTk047UxpFhvhEjtCvub87IGwiSOrOsTEdi7rjusmfWiCcSwsWClqDawLik5W6tWvdSUfsHwb
# DATA BeqstSblGlS3Gaq2+riyV0wqHufJghx/fIZXglV5lNQ99LqI+qcixTzVtSBROIjKUOVUI7Xryw6dlozNe9mz3aY0IVNcpC7LmE42
# DATA TNkxk+agnKSeLFGmTmXTASsqvoNIY5dcRk10KqnjDqAggCMzD/gQooHZUroC8lzoY/FYdW8xibC+k+Y2m1zBxTGsLYbvkuAaCkSF
# DATA wuNSC5QfhSspG5wzwml389Y2RUi4WsI9agiPLtNeRxboplKnFDFHmlkH1YlWIop8SxvuFJk9zG6VC8SDprH4njgUnizZtyZnqDBQ
# DATA n4qhwgVOKROISjyQFUuhzKoufDZTPRc0X6qVbt7h8a7jWcCHD6lM+Uo89tzCrnxYQyaT+hu0yhuSup1zjHCiAWsUujyj1AfnTO81
# DATA sy3MSxGGfdSa+i1mG+XUVSzsATDTebcJ69uzAqB8ImtteqitIqjSBW7aLrnzPV0hm2pDY+6iOrkbPXgER+eJB54p2asHyR0P0IKZ
# DATA Iv5ucV92JHhLHeJEx6eVfqoOQ62ZK8wBPYqpSUw2yaIYpLtkIyPGOpVsj1BqiKDIKvNNpztccmBjOMlsX4uuoFXt6BHqNi/yHsGL
# DATA imF9CulHQie0JSa2iaTtH5Naj1X3fponFlU+T/tfJDqiy8VIZVEUCcrUz5GWL5U5rKRhr+C6loKbrHMpzwoDxofkys4Reu6bLHe0
# DATA cWqnXiR4dBEEDCdRs6aiApeedGDOmIl/BXVXJodJEl/HJimC9hwWoF5kq4ATo1hNhknOYqdEJwrViZvahgEoXmbma9ZpddsUJksN
# DATA szhXyraCFmLz1gtGMh21puhfGQ8idcDOz40zMVXLSrpotUwXu1H5tho2JSo8HajAuaqac7ZlVLCdZyU0Qgn4DD5KA8dFzYQszh0s
# DATA FmXOgrhDsLpHjm6KJ+vj96Si7uXRAgNtYF2MRULCJF3c0gnQskJtHH3jknMwNyuThzOz67oOSZY3V1iXzkyJKVMRgDUCY9jkUoW0
# DATA zmLSgdyU0PVWh1XpyJR4zRvE4rEhldUYvSiSDHHq0J6V1CgRPk9iSCPUGyWR0xz5I3+YuneBATQJICQA58HtlHKOUhMukBGcuglS
# DATA MkX5UKVU3S0nxgtLyVWKs8fL9806WV0V0dZs2jhXmYsof1xhbyjnap2O+9jkk2f2VCGzyBPcU2sOO9OJrJJKU+U8tiSWGyDEOk8z
# DATA VRu4xoIDgwwABx3/40TLWVQ2tN6gkmeeidKhjiNnih9SzLVk+0qgBGGLySMQcVUCIVDD1Dx9yNLFCda1F7qtG796e8t/GSxgtdrN
# DATA 5oCzfa50aVPLuafPSVBhs8VKx+7EeLaSZ8gcxjTEhOoDijFpbroYa5eMU81a0keAr2nFeBS7+YvasW7HL9U0qdRSq93wj1L/dAXa
# DATA BTWEtT6mymIV/zlf88FaW67uHDsjIqmY5VeVPUhl1VZUsYRDFZbOaACtqWwyTGGIklCnxKshyoJpt6rSGiARhSyOq31A69/VYQT0
# DATA +NgsxhXsWSoH+NUBriyZribLYBZzoRzOmCtUinIcAKqchzqXhT4Jmrp5TcRKwfNuO3oEQODuARXsyDuFFDdE1JKjzkS51fk1iqKT
# DATA hgsWPJb9UJYbKT76IKPWc6zdCm8Ba5laot7LJUTK+RC5mol9fhpto5S0vtS5PMHBkja5KZQwXuD25RxJlTHmHtoyNXZanQbe8ZXC
# DATA /I5Exz40lcafYq610TrXX6PyXXP0BO8mDdHTSCHqKJwY4TQGq2o4W7f6Jh1Pl9Owqt8vaIITcxa1WCydsv9oSBnJ02cyyVazyq/X
# DATA 6EQHPeSLvKz4zbpimlqAqXmwcqc83c61I6XHTB8+Jm0sKFL3dCFrfQg+ABmly3fJqdJAF7XQp7jl+iIp1FIKDDNiu47t+nPvEn21
# DATA D7brizc86+KNNVekqIQi6zqiyNG8OeNDeRy0r+G7EqQ2dPIFaWZvRFpimZJCjExpSs49HJLHXHrPyLobfviMIZsNnimKYsrg2tUv
# DATA cjdZyJGp8hx1yv6wz2845T8oJ0yfqywWbFGJ12au+tAFFS3QxVtIQ6dzv3bulNpTj0AB8qQu8iRYIXj5S+eiK8fhhnNFeQrkJoUO
# DATA noMlF8lZscCUXVtIX3JZl3WzjfjxHnP3ErNzjA0iyuAv1XQEFNjdeYQA9B9IlUIsHDVPFok+ji3pq+aSIsQsAstZpfhChMeG8Bor
# DATA T25ooSGAZkHTmIrOBvJtMdMhS0VhgB4uA0u6KdLFCuaP5KFazFZYTVGnC3r6HIGk/ypjQ+eL8wvukb1yhHk5hG3I7scDL8afzlqT
# DATA qF5Ls98IGs6eJ/Zk+RDXXBkkLh2VjKcA9TSgC1WZzoHAdy5cWuZpyDM0VEyq1JYho+vWuluJh1cGxYPkZDIQw6tUhcBUX+Tm1GB6
# DATA ZWBapM66pA1mYTGBdt7e8n188CRSd92NV1isycvfJffwXsCe5NhGXRdTeXtbycR15yYQuuF6gzI7jciKBCk1i/FCvas3lIfJqC8v
# DATA aGmVgq9ngoi9FP+cnXNLNaEke9uzz3xYpdpBoNpvWOppTknHU+qSEJ+W5EyRPip30ynpT5NSF00SiYPO7JAnsr9eQx8OYJL6So4H
# DATA INP74uDkwD889Y+O/a/2Tk72js6+9p8fn/jwwH91cvz5yd7Lun92TN8PfnZ2cHTmvzo4eXl4dnbwzP/sa2/v1asXh/t7n7048F/s
# DATA fYX3Qv1s/+DVmf/VFwdH/jF2/9Xh6YF/eraHLxwe+V+dHJ4dHn1OHe4fv/r65PDzL868L45fPDs4oeu3nsDo9KL/au/k7PDgFOH4
# DATA 8vDZgQ2Tv7F3CmBv+F8dnn1x/PpMA+8dP4dOvvZ/enj0rO4fHFJHBz97dXJwegoAQN+HLwHiA3h4eLT/4vUzgKXufwY9HB2f+S8O
# DATA YWbQ7Oy4jqhRbVXvCAz0//LgZP8L+Lr32eGLQ8AX3hn2/PDsCIYg3O0x5PuvX+ydeK9en7w6Pj1AYYoohE4A4SeHpz/1YQaC2D98
# DATA vac7AuxCHy/3jvYPcCxrzh4sE07X//r4NUoLmPeLZw5SEFEH/rOD5wf7Z4dfHtSxJQxz+vrlgeD79Aw69fZevPCPDvYB3r2Tr/3T
# DATA g5MvD/cJDycHr/YOTxBL+8cnJ9jL8RGSUL/BRw90QO2FyndHdnGE1HPwJdLG66MXiIWTgz98DfNECvFdCsG+9z4/OSAkW/TgfXUI
# DATA QOHKaaLwmSjq9Ao8METxNZDXsf/y+Nnhc1wSIZr946MvD74+9WyMAI4Nue59doxI+QwAOSR4AALEEK7Zs72Xe58fnFpUgWN6culx
# DATA 3T99dbB/iB/gOdAiLP4LRtPRKcwVlxV+kE78PVhf7AEJk9fQew2bAInvSBENjI2/2cBWzdhFgvRfHJ8i9XnP9s72fIIY/n52gK1P
# DATA Do4AUbS/9vb3X5/AXsMW+AZAc/oadt/hEa8Gzpe29+HJM09tMKLZ53uHL16f5IkORz4GFGKXRHzWSnCL01rdw8X3D5/DUPtfyLL5
# DATA zjb+2v8CluKzA2i29+zLQ9qKMg4AeSg4gdlRD4JHpLxBgw1IvPxDU99p4YiSkVqRw+r0SShsNnFI2BzZ0IVbOE9bnBCjWLSfSYoF
# DATA LfjwEldVltx44bx8QI4TzD1UDuMbtoJWZO6RccPasfQU3KjDQ1indJLymV883PSWboPIPPSbjrJ0glUSqGg0Kx+ocifXycSCvcQv
# DATA 55i9KhnZORNmDqO4iDDH2rNcITKdEoFVHUDMu4VtgfxoOUtvUPyCr6XaIwxw5t+ZOnXwNUqxI1BHpf9Mhx/laiK5OXJu38HAlbTp
# DATA xikJrwmQl3RoNQNRnErwbpXlDgnXJayWLbmYFGZ4XlE4RmcKS0g1WXrulbSs5MTqXnK+GMO6dtm6fVoHJzNzFuFMUgnrmHEfiC/Z
# DATA 6KXqVJzW61Xq6CGZRFkwxokhvPrtqb5YdClHcCjjzDp9wZfOYLxS1WCf3HqkTIkz3Cr+6NZbpp6oi+yKnEGkVKsiemTjbITm6soJ
# DATA G7F45eE8Jd8GO6lUwaPxShe1xdmMUdsEnPwYEUnvqnJ51twrGZ0kk25HiyQeY+At0LWjJLbS+EnuovkfY3G/n/j+j+n1VJ3C/Ama
# DATA eEmmuic47AXe0bdMO8uaLH3nVmYvWZYHnx+j6QbZ4xXxujJJCga/ybdZeFX3qHCtaKE0ivM209M3bV1hIEod0lJmJ2wfWDk215Wi
# DATA hfxfKVtP7fuJuR/lJDfsZuzl9SXA5Tp1yTfq0mkcP874kTvs6d50NHVVVqBNuTq93U20fLBvz6n/ZrDIxhxQNGbFxP6Pr5bLebbz
# DATA 5MnNzU3jcrZqpIvLJyoT6MlP6AhfRoaAU4EGa70wd6QgCV9LTgX70SW8SGdY0gsvOAnmmNQEc9P5GVY9xjAwFy0ypHzb8T1uSk/f
# DATA 6XhrEMWlvN3r5pOlko4sQ3TpGL7Vm7MzVcX7ci/4wqY86CMeqVAHUzneMWPudWJXtapQHPgb6iovcpnxObk4iDINA8cYgYlfx56O
# DATA gkU6QZyv4OGC8reZ5Q2X8p5SYI5uetKmHEleUjDUThjFy6VkPZnzuuoCpqdEA/r4QUcZljrAmi8y93UO6YhGwlQMiEtvMbNEPNnm
# DATA pgR1v1+8qFFWHdp+sDX5+jWKQGI1KK6Gprih0YU2TDqFdbW7dSPIc53b4NInEr1zvSRrMviDWJx6H9EN0IAJ78Hd8IPf/fuf5B/Y
# DATA IIf7B41p9Fscown/+t0u/YV/+b+tbqelPsvvg3Z38AO/+X0gYIXKFQz573T9f+jvLZ3L0/VRLM87iaezAGNBckKbjzpzEVF2h07S
# DATA 5RJ4L2Zzz+KJnAOLUE5Tthv5wKmXG9IuZ5HUuCJestlpNDcxjPnUnHVRWjJfmkslJ1iFkSs75GbLBgUufrZgcfVGV85CUbWaS6ra
# DATA Sxii3Whqb5+cUsP++X0YG1VTUAaXdBmQ6SO9mYFlvn9whIrKZ6CwYQ52OglPzvaV+k0oUWXuw1tTkk8BzUE0gNnktHx19vzVi6cS
# DATA BKGsSJD8gLgnM3UH5uVCXMlnmISyyUkoehQ02+gmCXU1Fd3lg5hWiway57WaPwO64ytmfQmaw2rUACQ+Wag1eTIKwjfQef3+VrCQ
# DATA mND7ULMZFRYtafKzsxenT3C5NhEdEovB8z10KyY5d7EEP5ONHLq5dyT73U16t7rVaDaaNYVqRWANsK8yQ1+0qPsHVvkFh+SYBmI0
# DATA Xf6d7H+8lxITqBrhz7N/G/7fbvYGA5f/t5rtdu93/P/7+PfkY/9kRSUBVXFzsCo5hYJYE9h7VEv2mC+g1PU/rgIwcTMs+ou+qxCP
# DATA d9EBA2CtHz/xKuiX4XNZlaeUkLz0x5m/q/TkagVZxc44q9TU43BxOwftM9+EfzbN3vmvFkk2DfYnXJ+Fv/l39otPwFR+Amos8aMh
# DATA WPVYOO/J78+p6ZOQ3jQ9RiN4t1qt+bs/8d95PvzD5F7+hP+4ldyQDk2PKHJX5YE/bXCvEnb+tMG9f9oA8yZZViuNSu28eeF/+qnf
# DATA rPk/2fUH/qdW1/gviII5WB475AarPnIO8tLm/LJSazAkry5rVbdnAV5ch6dLTFvboRRhsAka8ey6gR7mz/ZOD4avT15gcYy3O367
# DATA fk8fZ2BppKvlS7y0L9vxW80hbFcwNEA85h51+JHT110dVg/Mmnga8Gxh1Oo6cGqNLEar71WABlgDDKhqhd+t1BCdFXb3Vfy7mhnl
# DATA zt8h9k83sT/VP4tDc0ZuSEM8VVnTGre8Azt7CUqGQSKa1Tf02sFikS6qlWfCLOVU3kSVyMVqDHgtI22dW9+eR0X17t3VqkhzVCB5
# DATA /yoO31Cnkq+c8RD+uzvvyRNWTpTI4gB45J/+4QtTmQ+MeyowEXAuKR0FoRxnrpSja5tAZyrEymoLvJQuQH86poJ75MAEcx5rGSd4
# DATA EQ6Vdua9TQLR1Jd/in3h6ZgI76/15Uotf5qIysKZVpwGDXa5XG2jC6U0ZLeZYV6qN3FTMdIr7Wa739xutdrNDpDPMF4Ew2CCdv1Q
# DATA 51QOqZR8ZcdaJ4GFkJqtpjt+pbXd7ETBaKsdjDvjdqvf7rSb3c5Wb9AcdHrN9lZ/PBi0WlvhVj8cbY060VYrbobt7V6wHQVxczCq
# DATA GJpSJ2dV70Dc5w5ZV7phNGiPo3E8iOJeE14PetF23A/DoNXeaodb7f7WOAz6o2CwPehuhc0RQNTrNOPtQSeMetGg4m6TSjgOer1B
# DATA 2B+NtsdxNxqH29vtKOhEg61WqzVuDYLWdtRvReMOTqY93up0eoM2zGZr3A7aQdCz+rvgj3d1706xu4xvbd/FowmrGJneH5weHzUy
# DATA Yg9AvVX6ve5Xh3X/mpji8nYeY9kMf3d316+MkCyXFeBj141lylwFmOcONFZDIP3YAzAPb4Tkvf8CHsJWvgravT4wL673WmWoeOxa
# DATA rREll3EGO/4qfosbSJVnVvfuxdGLGLTATME6D5Y44PlFXQXQgaLuakIiydjnhv7v/Z6eDMOGE+JquhV8+NHeAnTURpLRX4GGHkgH
# DATA VNJiFmIPwAvk2Wcr9BfBW/xBTcIhUATqPIdohLp2AaBeEUoEjprhW+jRqTJKsXgppgVTmwaW5NbDlOLkHJoANs4bjQYOU/f5OwOi
# DATA GV48yeJHAcdj8WvCTfm1p96dtToTUA0U1gzuHZR/hCjnYSr+n/6p/xH93KAIR/YVqPrVylvY9q2dCkxNhqImPDhjY3SL5XN2fcE8
# DATA mgtV6QcNoWofzIAKMup+V+HToHE3R4/TINT0WHfE496rV8PTg/2TgzNNpwTcJnSDE9i8blU0rTrjhMkcHfu5oZ7F/HtyXa0EcbYJ
# DATA I25ehtMKrU6dZ9UAyyYg6gPB2mrXVLf0IsjE5R5YLWfBZTXXutWu++2tmrtGgh9M/wqW1XPpRKaS6wBfrqtxqFhRtXZRM1u8slqO
# DATA txCbd16Q3c5CXTPdz2bBPLtKl1XFKtXiMy5oZ+NqgeWGEZ1R40d/sooXtyfBzesZhr2qG6cHLw72z7jlkII6z0+OX9qeyiHL/oZ0
# DATA 9hVltXB7frKrFIINZyG4SOIuCfFT0CH4/cY0mFeXxNsaZlCFPGvbzfEuc6Dd8/NKEE2TGSwVUcCQv+EOq2ijdAirgzl0mW5V8uji
# DATA wmYMuD0IxAZssyqOBtoicZXcr62LWs3SR4z+UK0ApOOJXGKMMezwVlBuVA+DD3QYGHmL/8jNDjKtkkQINyzkYjlcrfgbPkRI8PNy
# DATA kf48mA1VSWX86RpDz7oxfNQPL4wMIlThAGWdqheGyGbwh0U6ie23cXbJ5RC2JZWLA8VxhWeUi5iVJzxjmwQsiWD/nMxGGImDrWTT
# DATA R5EEzsNghnEauiMkiSdRdmFx4hjPNQPTJbw6PJ/flgXZ9XUvLHSYfkCI2uQEQpS/VvxPzAtPc10q+W0oRDcFzdgaaMdqwnDgc4GI
# DATA 0fXUocSPqGuYBH3LQUx0UllHhJQYh7UTudVTnTn8VMjPwG9Ox9zDEirCEkK8qHF2P0/gNqVM4UctylYwe3z3R23/+ASzVz7DMGWE
# DATA fG44TzNK3yOCZC5S53dqeeSrsXa1Xvhpw1DIxacaGBBtTC34SU+ZGE9IOlHDmloNGC5eG8aPPoKtQiw6GgZLhImlB327aKgiBdWw
# DATA VnOXT4ZuYDq/9GQGph8D/DGwR6a1hZ4eWletZAgG0L5wqLSAqSTC9XXHL85caAs5AxInf8J9AH/yPWYUNI2xX9Rr1JY9x3qF8F2m
# DATA f1G7yL8IE7tX/vwHIbYfvVNDmHWqbFQ+CT+B/9YaP09Bu6nUK7U7JsWNH70jIrnb+A+F2YsJhUxHsY3Pbg8jiwvl2AwiH9gKglrL
# DATA eQhKNmOOK1byr+gd7Sq00HuDX/20IfwPRkMtzDzRDxpg9V2CEriGMmRsquYzSxU7zWz9tWSa0kymmh+ybBp6KtIIBPYlgmzxb+Jw
# DATA 1uMHqRmDvCuOUMcaJHixDHga3xoriCJnrOIbd976bxYqZCOhdlEmWx1pWrM2OKVopTc1/M85/4R6Oivf1m85yJgiz0Wbw3ZJdGE0
# DATA /CLlU1cXtVw3hpbLuhKpiAr5gZKMhY7PwxIfk0vfJYoTKkUMEjVB6YW+NHT55C0ggdwZxJnIXd4yMxwcd6hwkrp2cvKkd6zJ37ms
# DATA t1QY1Bw1glR8thXKFAjVg/V+g4evlfEDWU206sik4o7L9o8QG+WtIf/R62GLnPJtJ57PSfScJZkRejaUjBSYOQKDCLh4un4T6860
# DATA cYfncstfkAY5RJkeWKZUz9nAJfvvghwWxtK0qFVDB//BNy7Kdm7Jb7TxGHsPc0SRkRhU0SjPS0r4XNnhn6RbESx+Jb/Z7nIUe1du
# DATA gOfsMQzRVm0DXNm0weLy+rzN+wegjcFsuLxaVopa69R2zT2oo+nWJNHBhhRPGe6bGWXCDbHkB1eyGmLAEb6LCB2yQ3toRtyoFIWp
# DATA cU2ik6dUfiZ4FSGWp9IdlW0bbNVwAakZVdUrEj/rKNR7w53n00LnHz354/Ng8xd7m3/U3NweXnzyoycNTFYlA4+lLHVjIWUdJeHh
# DATA RcywWlr+1bxsMiOOYbiLd/3unRqQhlGrUFs/CN/YYjy4oXGgAnUS2GU4EW+bCVFIUMKg/ol6H2nd/N7I/mRSKetR+XPGWSN+C4ud
# DATA nQJBswsKeDz8imV7noO2Yf2eN2Asm2sMXVGXnxbcF9AT1TSvPvlm8c3sySVsum8KqFUsUxy+qjcA5Zw+1GEI/J/VmXS1wM4uWNRx
# DATA CaxH+j+ldc7zibM8vyhZdw2bMQfyi75OEmAlnpkR1SBIjm9m1TK3fJ1JAKZd9vQcH16ULoMGk8dCyi8BmB42cr573if8qOB5/zaT
# DATA deM3Nt2vZgyWfWOEJlFD+v4npX2Sh/6pj/hAY8jZMQ5USPpPdZjEbVjV6DhvXeCMK6RKi3paEANFNZIUOr0ojfkKaKpkv96VaDzM
# DATA zrXPLmdDWp0qYaekR7aM0tWygYXxgfd/ibyDDldb3LnISjKesNWtEXaIIXfzlQ+lo25aZNG9XnFkXhZX9lphp6bryLrS0SQQkcdS
# DATA DtiHxuNAYIlk1XVYdznsMg8WWVzNc7gmesmIX1nIyYGkna0Poe+VVkvIOVOXCz3J5YRp4hhA5KuiyZak1BildetkgMLUeW/lRIm+
# DATA yo79xKyINCisWo0pvom6JqEincQN+kkeWJEVKzj6qW9Wn0hKQq1MVfRmY4oZrpcxOg3WtJWwrI6oGr9+3SJZptFbdWxY+1TFZYwl
# DATA Wqw0B6xGg2VpGujs0kGDt8lyH1O5dv3WU9AmG1L0X7ILUIfCjF2Op1dxcf/t839iTEjG2PFwEtwi2cxvv9/8n2671+rl8n/arWbn
# DATA d/k/30v+50dPVtniySiZPYln1/78dnmVzjrexsbGS76RzudytIZO+CR+Zhk0pBCqgyJk1OC+eZaGb7B2EuzJBnTnqTKii0tieuo7
# DATA JrOrz+PZFHmF+vrzDG/R5s9pxiVNcKxJMlJFSV/BV9VkofvMbjP1ESsvqM/oXPQ8eEgxUdAmgB8ukdkCF6xiT9XhEHngcIh6Il2t
# DATA DewLoEXNrKaHwTs/plJhxc5DNEaMr+c2nQaYNUmJq1k8RObkeV4UYx3d+TyOVAQbrFrMpbqp7SirLckUS1RtAEp5bFmBCDq+B+yQ
# DATA A78gtqv4I/RYq+1cYFcq2O2r3+lqUSvuimunXyKdHUQXsXlqtR6kCfDMIkznMjfUh6yp8RXpaKclEtO9WN8zVqQq9vwOZNeOf0/3
# DATA 5GVxxmjgt6xac2xnnhYvhFobpImsyh7JwoLoIBKSayOK4zl+kNY1HTNSd6AlyjyXxCX+GQOD70Aq0OgAkpmeNDivwB4kEqygI0rm
# DATA WfLQnjagzzyhAiICBC3g+YVjLV+jayu2WjGA/DPCd35hgVWyOtRQlodEJf/C3WCkHyiH00RmUWWnoLRy6/MKZyPZs8w/sabozIB0
# DATA c4C/Kk5wirZmMYjmZVbJwf5D/1RwQTfYY5UvOXPIyRYZFwTGjCJiLNlTyayO4nASLKwyDqN4kt40Cq5clRXiYJO9IAVE3k/qhMuK
# DATA XkN6tFNqgfA2r+SpxPk5j7wxlZdOV/PHYM6ZmEXG1ME6Cv7XmN13nZkhanvTGZouh/ghwq5EMS4pA2wReYQ56othOl9K3+5EFB3b
# DATA zS7OVWclBL+mYX6ijtdPWBfo3SCaQGlV80rISytipwqdkQzGzipzWu7NTdBH+cOfrJIYDCLJVK0pVkwZfFFWZOoXNhgomhuTNIiQ
# DATA Y5aMBnjFowkw0sfQGQhPBlhvw6jKXlvJJya7hHMFMaiFe3P3KJ3FMq2xFMOnlnIiXl4zcE4C2KQ8fXnI67VPxC5kQL+8oJYVEoPv
# DATA 7myCcEHg4zDUmF+EqTZ4kg2RGg1pylzPfX0n71QiL6Ox1pDhoEPzcSM08KQg6FXDKFngAlZqxSiK//Ej+5L4IQcPqTOVsFwv7/d8
# DATA ikWPuV8+sMmvydHcFRU7z2P+Jf4uQuXiwsZzMJPsOqWVsE9vnVrCT0UvcdgTITG3A4VEzxaCbPn+HKw2JfPRlB4qqVxFrayubzXl
# DATA RObd1lZT+o3ANKeDQrtcx2uawh5B1beKMEl7anlzRWfy841+rLuwuI+zUxmCdXsUNhEB5+5VIiqqGYp6ybfdkMT+AIa8kgA/owYp
# DATA HRNV43cen4/NTCbVUCgBKw3YO+tkNZuRB4ut6DWtvoiDyfLK/gWbrHBHong6ost9KlfU6lZWPCT6EqhK11se5snsOwBBKQkzNf5D
# DATA w48WcfDG5Izj4mcTUBCrbWHcAZaF/RIpVtwl+3tHx0eH+3svhi/2vj5+fTY8Oj4bnhzsPfu6ohilHHgermZYNKu6SNNl3Rx/s/mm
# DATA xSLJDkNlBGwPealxOUlHVf0i7qHNjys1VwzyXVANrOFA9lcVvsRZGMxj8yaS+qKy+U30rtW9gz+fVDjttsE+Yhm9kWTD7HaKR7mr
# DATA Nb6Ac6kfAOPiH++RArUHmKbgBU97wOz8J5jmGb5ZzbMnQAV4zckmezEq8EiDl39bTLrG9A2CNE2jeLeZDvAkAz/IdpF3oEAC82aY
# DATA vqGvNYewpCOOVuT1IAOkaoecjKJGVfWLio5soiMLDdMG/qcL9uZV/PZ8Z8sKX9M8AC7r9TyZiEIndEIFQGys2rIUTPE9gY/94JIQ
# DATA pupM080rdHOMKZRMNVHA2Lu2FGmy6Ym+cSF4PYzVLIl2iux2GSYtl/hn0j/zB/kqWhMxr/OpAlBc6UgSvoanYta8bmkuhZ13ePTl
# DATA 3ovDZ8P945evjo8Ojs5kNMu7sUs+hSrBCxyUbnIGDatyoeEyjUvJ3X1MRH8fSK+PTveeHwyfHbx6cfz1yzUgWX3mUIy1SqOAw2cU
# DATA 1y7jBDZIsLIEE0qAEvui6jKCimgO3zQW6jAw8oCtuzP4b//uj5ATfNNA4ePwgzLDRbEISfvyK/tBFN2iCtIY0TV/m3R/5+b1fFYp
# DATA 60BfMlngM1xBg3/F/qq1C1ubNTgqKLW4LzxLWFAvuPSwD2HrZ8kvYv8n/pb/sd9qtrvqj41h0/m9q/zi4PO9/a+B7o6eH34+PDs+
# DATA BtZ/8vlBRW0UtVMx1myUet4F+lmSEcAss83vouRc4p0fC06PI+q90IIBaBhvejYEUVXck18D8q41FiQqKh/zauZEBPfgoD0nhNcR
# DATA 9snB54enZydfW2tqYG2gKQSqivjUSIGp8lg1bh/w+WbMW1GKj+1GMl259is6LclSEC8RhebYF2NxjJcmuM62QG5SjqpJXVocLIuf
# DATA i/pcauoz4JQuxr5Fet/lKLACfFrC7Gqe4g/9fR7C3EmVzAQVOlCzTNOGv8eMO+JaTlgpJltKSZNgJn0p71DdR68Mq+t1yazmC7zQ
# DATA B8DVT60rnrJlioaq9m14Jh/bUl1t1yZzzRqprgImMumPKYlVmWHwbJZuUkGYOV6ZG+vfAM5NQsRKZeNubnK2L35msiQgdLWrvOJr
# DATA vHGWw0faRKvpPKvqV0G8z7AMzjDIwiTZJeuAX2UP1FDZZ+9o9eRUC2wF6yvuB1XGrSoeU4tvP7Hcp2U5kcZ7lBOODmndFYBSSQPO
# DATA UMRWXQeZZrAkMS+T2Vsy/Cq1WonKaLp3Nr7LV9cz4YIn6FGstLhtinzk9Pj1yf7BOtZpeIpe7092KVQLepVoTkE0XMZvl1V4nKI+
# DATA s4vB1c0t6WGOF6QvKNXpfJm+iaVsLH0iDoNRvAitnkWlUjn/42+yjcq7u6f1i0/ga90amF2xH5PDiF+Hfiqf5r6fm+/MoGk70uj3
# DATA 2dhr3B+Ptr8RNqv/M/TU1sVNa3lsHZAAkee25yvLA2W5u/W+utfj7ZXtgke4pH8jL/SF6FOCALE61jk8ee4FckaiX+O2LBgpZr/i
# DATA yfIiQ6jllDhrGPXaLu/MdKHLjbCvQ0yXrGTj5LweBc/HI9RF67HawRpSpYSzFLpHP7vPutONnJVY05nRFmVos9XuGR7VOIkjNuRv
# DATA iKLJHBXF3V5T88YvglziAmuTfkpIpaohhC3ReKI5Dv+iHVe1b6+O8iqLVWUx64XYQWL0ViyfgEXP+m358ITedLn6osx8qcrvyqy1
# DATA 2P3Ctmceq/t9trf/09evhq/2zr6o1HLglVjfa+xtaR9eQdsqNRXVUJvZep7VCluzm6wKlBrXzssFKEQ0Jnxk8fxdhU6q7dgLq5L3
# DATA dlQouEFBY/6VlzzvQq3gAKoXIxTxV//3fBh4MLhbsxPF7S4jcU6Pmjko8KCDJVg5VNlg7ywFc4do0PAfVMzY5bvDM7yrCbu/ZrPh
# DATA QpW/cHkjb+OYLr0D2H6RzKsGvjp3tUYByFPYWoz5H+3yCOcKvRePUQ5EK8Dqk58fPBs+e31yePT5cO9k/4vDL/MqQokfxfYSuY0J
# DATA J8o8MVyKPfz+Z8BRDlRpgyKymFlheU5gcdRTrVSg0Nglm+1e3Yqs9DL41dxcnko4Y6aCGUvVyvv/98NfvP+bD3/24a/e/9J//4/v
# DATA f/3+X97/6v2v+OM/f/iP8OW/fvjLD38Gbf43fvAv738JX3/5/p/h75/j3w9/xQlYSF7KI+VEqVS9RomwT+JgtpoPjbGWd2g6wZ5C
# DATA XgX6dTJfZ3mgdch8mvTmzFCuq/66ziKHP1ICc8EGRgai/HINy9xYR9Df3QIuKNZuVzyvUuOYJYo9e9TS3n38Mdu5lnNtp8w7dpez
# DATA ngmXtBpGSbu41yfBQ8fxrGCTc91hZc64ZoRl4axmpMdhDj6b3ZZ7mnIP2fNmJoInXErlXKnypdmfv2vyekq8eXmTWzn39OukkMaz
# DATA xzmkH/LA1qxUj3hGXgE9knLmztDUnYCdlN8dJinoQZfod/J+rvfgiuNozV5xwgr2hmFK2PXL3DpekSLMUtecpfYVUZUQzn3z1POj
# DATA wMrh0enZ3osXB88EOAqrL/EGrPucvXU1ZQ3Nw7sCZgWdo/LO3e98dyr5FvGfYkYY9GrBIyYDYpamhN6xSVTquv4uQSDsi8SPme0P
# DATA /YO3eLoyWVJ1o8UsmDyRaohGGeG8GrocJ5nwpS4sc7870soQgAPIdHX8iVengAFsZnSzKL5WKHN/fYQz3wT4LNU3cdIfiArt7Aeh
# DATA QZVPcMGsUUB1dASrF37sYON+NzTHG58d4tUfxydfw+YYvj49MBCWjUd3i2uUPRjQMJM/Qz8Nb0I9onK6SIYFyK7QCrBavm48dve4
# DATA BI7a45Iz8ghmMTe6VXkA6Or7zYeUzoBB+dbEZNA7myoVCvAW0nhWla/EAfG7AYzGRLO2uEUr53ubfxRs/gJPgJmPw8bmxbtmvdUe
# DATA 3FXqku+20E4bpSBZAzxGaLw6Of4DWEKgGLwHxqwk5dvv+iVuYH5MoZ3yBAXJevit+YqdnCbUVWyc/pjVF4avzGn1QNSOtTq8lEWj
# DATA hu/ZUbuJg6i7ufxSHq9uSyFuLiUfrLRPZnTrGp67ruILDvsshCWgrGbK3FSUCayuIrpdvgs8q337Cu91oH7WjHDe1LYoJnnggI7T
# DATA uc60bpCsUm9Jc3koY+RCNAeOOeT7djumNbUdQ9yJ7GjyjRQzBCrsH6D0AHIMuFkR610F/P4D2QK1EjNdILHUJol0KmPd2ifr3lSr
# DATA 577I3+5/E4sDGq8AWlXiEMAkb6znk8p3IS4sviOLsaMwis4OXhFqS5/EaaBO03CRC688ppEnoaINJsDbm4RlI3tKPRM9luHOlV8N
# DATA jw4G6IscLlPOdkfareZ8/rX6fU4XFW17Fo8DuncNbPYJXiOgixniLwtVGhWPEppjD+wQoetQGoWAiprYLF4tF8FkqCao+st4luek
# DATA f87FHbkWb3aA8beJiXW0RC6eHA1qOGpWAHpxO9Qc36IKhZVHxJ13fksmt6Qb+kVrWjeZAZqGql3J+QybCyvJYl75aLcsQJBDS/ma
# DATA kf1Ni2YChsopZznvpQyQWO3G7SGKMqyzsmosLiDHBDeNcVN08uUEMm50lqiS3IhfOk3MHbQkqI2GnNrookAeup43Bay1w0H9ljb5
# DATA RwoXTnDDFg2aFncKHj9fWWMSIy11U5YDrp2GqxlTn1EInH1yr8itsyJgU9nNsExpEqlbK6yKeuFBVUkyul2/C/HsvBOj0PFqrjUr
# DATA MNEy/WW0SiYRf5uvOCuVKj7rBpSpi5QhIzmjixR57OiRVuPCGJQ7pvdvDdfHMqrrzzWZsm7ur4Gi9LVi6JX7KRKKVIqo6tbnyoq4
# DATA KLUgzu+zHi68YvaUHF7dtfQgPoNfdspE8nzWAnMwu2ZIMLgKnEvaq1HubW6j5LxyiPXB2Udn3pYfyw+wlHrx6QLDkyHdvHh49rXy
# DATA 6JdkggGfGEpw2NeAVyW75wijNSDp5OuzGG81lhQfSVa3+cWaOLkVI+c4Mo9XAgySz28KzENR+8dDww4fDdBHuzZ8j12MZ8f7P4WV
# DATA +PL4xeuXB49ZEKWMGxsbD36fKlIuH9eyMWT2ZHrYhBVV3LNrSmLW7dNJjnRVBkepFBDVQ/Xiucv47SS/9udwX/Z5Ba3aFO+oyJ5U
# DATA SiTMA/GOhE6cL29LSA9glrmRlDJJxuqdqplXrSyoUS7OdMd1Cy/ly65B+IhhKF/rnOKi4hr67dJ00TWSl4JwoBHtPDCJ9fC77Rim
# DATA ul+Qvk4zORuvZLQj0+8PCVLazXVeAjvaV14wlmoF314t4zg21R/Yua/emn+v+lK27Prle/QmZ5DyZbSVuLpfRSOljiVZ4pqj0pVv
# DATA 6gc0Me7T6rLwsquVotVUkuCvtNT7E/11qzXq62/CvHLU6vKwgpXspBC4u27nt6D4qs1j+TEeo3cWdU6lRX5LTe9b65zfn75ZdsKs
# DATA 0NDE5o16mg8qlUdBNCNSZ5K8R0WN7MYSLZGePA9vGhyS/BgOSc0YDlGOD4dyjJuqNizoUAtXcGjsLS5XGMp5RU+qUaxF2O5wCLxk
# DATA OKxZb2LQcxjIK1VAJIKHhXZBsdl9Rexabj+JLI/amnftMyThVYpI3j1/zPGQi/u75UyFTZNfFVBNvd0KFXwaYrFC5d5dUOFo6Yj+
# DATA YFcqydHh8MRQLrOGSoSQ7nM0WsySoJd4Ffl9HYjz1stCXarAxJMf0Y+dIPL/vP+b93/7/tcf/vf3v3r/3zAv5G8wY+T9f3//6/f/
# DATA lRM/pGxm8XiMCMOqUSjr/vGpfPhpfEufCp7101uY8PTgLR5Aff//vf8XGPvPPvz1+78XGP4OBv9n+PtL/8N/hI//jSD5Ox/zUfz3
# DATA /wC//B0mqHz4PyhF5dcN//3//eHPsAX9+p8Bdmj2L/AT9QRf//nDX+G8/n/KcvlnnNlT//2vPvw5Dvz+v3/4z+//4cNfQl//RBky
# DATA asgPfyUDYurMf6K+fgWf/vLD//nhLz78+Ye/bgBd/E9Y/+UqnsxJ5M+WeL0saYjf8/2P/U47f/9Xa9Bt/67+z/fxDwuUbZAnW9Lx
# DATA Nnb8jVGzF8dhp9NvtZvbzW486IW9dqvT7I86vVbYHYX9ragTb7W6nXg0ijv9qNketMO4t93rBFuDINzA/McNchpvqIt6NuQ+xQ1z
# DATA c88GVVOEHzqdrcGWypncMHB0B9utwTgCaghGUdAMo3G/E43i5vYg6I8BoK3BdtjrdbZ70bg56A5GnXjQjFv9eBR0+uMg6m2o22+o
# DATA X33VaRkIg+1OCQD9OG4FnSCIw1G0NRqMtoJoaxBHo367vR22+r1RK4q6QavVb7VaWMoqiNrdTtAdh01E0VbkAmDftVcGw1Zv0CsB
# DATA Ih6MBt1u0IZRtgaj7XjcC/r9cDtox51uCBOOuu1eZzQejaMg3NreakbBdrjV2d4OuqNOt7U9ygFRUvCrDJjWYNBtlaEk2uo1W3G/
# DATA PRrDonQG3VE/6sf9Tq/b6Y7xkqWoGYybbcBZZ7sFiGiPAVdx1Gp1OoN4HIYuNMx+hiO6YnMdJK1eKXVsd4Aytpudbhz120GvNxo0
# DATA u9FWC6h2q90PWmF7qzMetPtbo34/iDq9GDDTbfe70fZg0NoOo44LCd1zNxQhvAaS7navDCXNXqsDs28321vB9lYYdMJW0I+7/VZ/
# DATA AEvSG8fb290+4Kc9agOoYTceNaOwH8POguUCuioBJFsDwXa/lESiMG6Go/Z2bxyOg7CzFfTC5lYfaGGwNWo2B/1RqxWPxmGv346a
# DATA zWCruQWkGjYHg9FoMNiGze1CAKoygEDHRcuhgB3X65aAEXSa4aAXdLsAR6/ZHg3i9ihqb0WDIArGnWAEzzrbze12Kxy0BoCYXjuK
# DATA orjfGsQDQO2gAMbiF6Ngto4quq1uuwSGdtQbd0ajUdDv9cNmcxuwP253B+1x2GqOu93xVi+MB8GgOdjeHo/Ho+1gu7092OpudWDF
# DATA mu1+24WBbt8bg5ZzA3b0Omw0+80y+hwPRu1Wa3u83R0PWs3tON6CxYc9EXQ7LaCEsNPdCoBpAbPd3traiuNxpzeO4KXuONoawx4u
# DATA gSQDq2sdFN3WVhlxxrDEvXF/e9SJogEgfXsAXHLcHfR6IWyf1mjQ3x63ghZwkFYPWWs83mo2w624i4sZBd01UAxDYGaT9HINNEBp
# DATA 26WU2uqPxtvjXi9uBlE8ArwPtrZGwDejTtgM+qPudtzq9YCHjKImkOp2vNUfdJv9oDcatcIgbjVdcEjhH0pSZrK8Xbdvu72yBYq2
# DATA oxYwhrAF/4P92YWt2Y173WAc93sDEIGtCHjreLvViwdRGEXt1la83W22tjqDdivejnKwKNN4DbmiUtMsAWIA9DECHtEM2+NW1OvB
# DATA /8bjXjduN5sj2ExNvPqtGQL3aG6F7bDd74Sjzmi7OwC1qQW7OUevXL50SAJ9HTJaZWQC26ELg3e2w7DXicPtPvD2VhNlPGyNZrcb
# DATA jnohgNru98ZNgG1r3NmKgbF3wgFeRZdnprbdtU7adWF5S7l6G6VsDAOHAcw2aHfC/nY3CoBXDvpRvN2DjdsHAd/td4PtDki7PrC+
# DATA GDnJVhy2eusBGZqLLNegBrhCGc1uN1tBMw62tlrBqNttAUMLgTZ6LfhhuzcKW4ARoNHRFjAYYGtBOG72wz7oIG1g8EjG94AUpWhj
# DATA r2P2vU4Zh2t1t5s9QEc8CoGA+xHI4XYL+CtIm7DdGvUBbdv9Zh+gA1ENKtw4RKjjbmvQbsJGumepTAXDdVTcafbK9CRgH7A7gIBB
# DATA WQy6AVDNAIXbIALGtj1oApvtRoNxACw+HrSCqLvV2x5twXKGY8DXKBjdA9L8HmmISkevVCDD/3VgM/UGQRe29lYQg8402oriXr8H
# DATA xNwZR+0RQNXuNSPQXkfNMIx623EQNLeBvsO+C85yslYad7f6ZXyltT0AogCBC8J11Gr3gGzCMOzE0Rjk0qAZjrdAhQQCGXejdhyM
# DATA trcjaNkBkTzqNwedHL2sxjfDy1WwiNaxWiCHMj0NBG6rA1u2F8ImClrj3hboPEHQb4XA9JvjcX8cbkXbAFW72wKNLtwGXTrc6rVg
# DATA X/WaeaWEvUSbsBbrlYIeqOBli7ENSwyLAWOFwRiETgA8btwG4b8dAPPo9APASht4Xbe5BbwVKDgGXW0QtcZAIlG8taGvPiBgNvhq
# DATA JyRG+nrNN+8SFTbajXYXXrjzfvC7f9/G/jcK+L/B/d990M7y9n/rd/b/v3X938+wVkQw89Whi4UkvEn5XywdlEynK1I46n46HlON
# DATA NKYnP0zxHsH76v7y9ZzqW7xYzFL15fIXyVx9xotuJslIfU3S37w48NVqmUx0feBggX4K/TWezu3vXDIY8xNO9vbP8NaLModZxXt+
# DATA fHx2cILJGZVvZj/0Tw5eHu3tvz49G35x8OLVwcnp8MvWN9Ds4OgZtfmhD5+G61rtHe1/cXxCN5qTqxZPiC1GG9VPp7U/5pbDz14f
# DATA PXtxMDz9Yg+47G7FvgWk8qONmvf88MXBKaajVPIbvMJ5nqKq4jfbLZF3mpf95mgJ9uXFFWOx4TvakKXbIyfqU06U6JaW7a1c+Lbl
# DATA 5QyUU3MLEM6tkdergIWnWhsjtJQ4SvB3xzqmCVkCmu+0LBglekJiwDnfLVMKfxc/GX7UHqtKzXu597Phyd5XWFq+7xbRoEe44PCs
# DATA nXuUO1kWVXGxVV1DrMwdxSHAUXUqYkhkiJ6rK05GfLlJnQhcl6mT20qsTuVd2bYNOeJLDTCjWl2WK++L8B6+idVtyzve2qJ0Fao1
# DATA pf5T/XRn0zr9gN/PG5sX9k+1j2ufVlSM9N4zDnJ/gTAvgUoXZ8J8/SHekBCr6zwkURPDPku6OrJa2VSHaCj3YpzwEbHlag6bF2uM
# DATA Y2gFI7xSehHrESUZoAPrOXLlmGqL6xTVvPuqD6izmwYaVbqzUdFdO+vIMOCdNAkfHVvYr+Ctv4jrUZpOqqZT+NWaiS6VDaRCm07Q
# DATA yRJh1yYwfqxWkXdoiClNVeaRNf8nfuu+xXimb+aT5Rin6TJemDNKwmux6MjMCbPR17q09+U8uUxVBs+XPeS2jXgWcfYOsOUHc4wP
# DATA ze1MZRCqhSJxmMzk4fnOJp7qwf4vGCR8XlZCGcGq4kM7qwhFxrO9sz2/IhUU7Y2BD/f39r848G05QBtEfe+072gvYL+12mNO1r+e
# DATA xW/nfG+IM0tfrioy64HzYpGlK+UwEVBm4b1r/VIuZDQ6howVzEJQIFx+xMu5wMvD51VmQ/4nzI+EPhXEDo3K2zkILVKunTdlSaqj
# DATA jcpG7bx1odkiFYfS7E4ntNwzAAgU6KZcTG8QvM0KcOd+Fz/DcHV7V5k6yYGqnjIN3ibT1XRXMXnDIR8suJk/Wl7E/xeMbTrtgBXD
# DATA MCdlNQkWVNPBnPG3Dp0jNfIA6RzWvQLEV/ODDJvFwdSMRVfg7crPdAqhKjOBPlsO7ZBwAK4gzx8BL9U6W6apP8FMG5dK8rJOX7fA
# DATA dTKqi8C6ZAGHxx9g9E570N96DK6ko8L4MmPrnBv2rI87xyImcU+8q7ARS3doi7CpYxV/E4ar6Fodd3RdKbx6rt66eHBfvZ5lq/mc
# DATA slHVjlJwV2r/+hKWoVMzufjusrYcKke7VaM5yPpWQ7LQogvH3Wov3DFj3SnZY5Weoqeq8pTsN1xbUrj1qUIuiaKOdso3pLH7wczL
# DATA FbaiKjXPTZVTKgCfyimkjZUjEVfPnBDdvIA1hp/mt38KGn7tT0Xp/FPWOL8BlbMmR0cfIQ4d7CJQVDOnIGstLHKxCo1ERBmpLbI5
# DATA 9A4g3xLvgIfpAnsw1WO+LdwqZ9aFG5OTqtwxw4I52ZmcO1wquJr+j32nEdKBYtjfEg4slGd2Q7aausM7OiATgKrbgRQmVsIj+BjT
# DATA 1jouilvBkkVcKV4SyoCt1aUsmZRNdOTgO1z9HRZhdHpeV2fi0zq6yBmdLZcDPO/KzR65bEzSHotVeuwzQA6H19v4Tlkacl9dVZRE
# DATA moRduUjYt9OLrvjLVgtJCqxT5KoZxJ+5RV5BoOZl/Op+PuA6XBBPDkPwo5SLqOE+qDgiRljNR7ta4GhM3H+euajt8cXia1iP03OR
# DATA BenLL21xTK35yEqtUG9e7r9EyF16t5BbaFNeKWo9yaurGad4XyngzrrodA3x6+v2CmQD7Muc55Cp30Nkpni0fqkk+bbQAW4i6xXY
# DATA BMoXVWeNpVa3N6jVlEav5YtjSClEA8Oa+mfmSLesJO7Rjz+WmSsYdnCMu+Ly63OILujO8TtJmeb0elrsqkUraq1r+faqClwfQRWt
# DATA fzqKoyin9VtKdc5ulDPjOdsxX4HvHiOyDvor2Ai2RSfGMA4akYOvwvdcorl1Pti5KDEIHSOQtsF6k89RjtQwolzIV2T+/XXFVdcL
# DATA HYW7Eunzi0RO4rOntjHqd8UqkiHrmlytfF2yD9CB2/gc/oPHl2nfp6Of7yZp4zNc58PjKvddK7UcgKRyhoNyfeUNB9HcHyHzDtxp
# DATA ZgWxp1RAObNMsxDXMBs6JZPA4fl0wW5lscNmkGRgG1imiGFyBamKg0DF8mO1wAblAemKnYe42hnMAcTVbX4Rs5wjgjslEcndl7oc
# DATA +BmYjVLpV7/YkNK92stonijRy9jDGiNPKmachq488s03+Z8f54HAa8YLJCp4rORPuqBwsUa4sFAevyVfPc2Mm9SYstQNHTdDbdbt
# DATA ilY1T+dVxedq67i7fs1h8+qqpuJzrVLNonhRJlPCAISUXQ3vIZGSrpbzFZ0bMIRZe4CG+R1FujdrKLdUBsgJx4dEQd6rNRunfNCI
# DATA gDkLFofwS7Woz2FDorc6f0QI1UeMWPi7jrZQ90EQdLvwp+xYDmb305Lj+3UbQa50sfi25nT8W5UYGVplizjLqow33MCkcmNFBYJq
# DATA t6kraovQYEGhq7bhoj5knz3ouqNevq1VQy/5OXtMwPyEI1HsOaSCKNi4IVNXri/tYsu/KSLOiCm8kZdReZ4Afb/dof8i1242L1Q3
# DATA bL/QAzwCFcwuY/SO25Ksji+49SQtaQ4dKSgwiKb0NK5fzlEusVOovb2X1nmrtaNamXbmlgVdsEJ7KJ/oTw10IHCBDdZfapqdUOxO
# DATA 7B/n7UqJBqfIJGfAaHcK6ru6py8PTk4Pj4/UwFzZo8E+0ce4+qRXKSTG0Qz1W4lZoeVizqizrLlvZcK5mOC7gx5jxD2GFdpuYvup
# DATA IhG8WZsqbajzTE4V0DUL7BAOkaEpq+Ks+veNKXI4CWJk/R5LJra9q12RmE9jvJE7qtO8W3Jnranr1jzWhYYFH+8qhQ40Exdbb8fh
# DATA 7Xf3CiDH9VW7u7M2XtW67QEnWad3MMSo7nVC9jNb7rb1pe6K50k55IILQK3/I138lrtA96y9/ZZNwqe2LQPIenY/66g5rxGc6kZI
# DATA aq22CPsLRHYMmS2yFFM+G8OrxLewhj8p8raMTdW5RtMjzF+6kY3LHC2qBirrjjeKM3/zttnkSJdps6YO0CNFoDmppi5O0v2yCXzP
# DATA 1V+iKYF93OvJ6T5l4JpuAHHWunsPFcYpnAA3jctCOmvrLz4aDZfxLFaX3Xi5W1eLPgd9kPped4MqP+l6GtQZQH3uzz4MWHIGkEtw
# DATA vQIVK15cc6GtKMCMkMgCuuFLpTifEkcy2KW3ctUN1cPM9SZJSrjDnvqSw0BXMAC8oOvCUo2piObS5DAZEmmUlC/Kr3XV9gneXz9O
# DATA 9L31pBBjrlFAHIbKgakkJKRM/Ixh+XHydrfSEANvE6MgyWLX2kC19ZT1GzpzdM1xA6fII4cJKb79mPe0E6fbddvrpqbav9py95ZO
# DATA SDN99l71UF60Q2hTSBPtnhg/lN7UTE8alJmmnEbv6Fvj4OBnh6ewJeQbiPCDl6/Ovr67p8RK4ckP/b0Z3bVkBb/x+qb5ajRJsiva
# DATA BhnKerMH1P2iV0lW0t18kYZgpeBhfCofsoQtE6+AKfCVfr4KLqnEDiz+IGl6ZbP/TZjR/QwJKEUddy/hTVwPhXBfdkH0vy6rKq2P
# DATA gZPXdLi+QILTLI8m80RurzD3qHxkcxLrd4Vc/SbSs1NZxmz/R+NcfCjKuwekgSxUMu1KKsFwcmRjMV0uYmsz2b4GV/VY68kQIqEN
# DATA 77zueHDtNCV6QYfrwbSs/VYKD6RzRWt26QC0DqieGsYIKnWtdz1QMCBfw+DexoSlR7eW4O+jmyNNfTt4eEGKzR8obaCqGWhEUrUI
# DATA QqAhS7K2dN0BUaMn5a8yzq13HWO+0Ild8IBLFiitl5pKmpBloOmqB6yv8hdLI2aQWC2uPVwIg2nzf5EjBvnU2+8//7/V6hXP/7da
# DATA /d/l/38f/zY2Nk5irFDlZ6s5XVgTR1ZlZM7hllrWAToFMCE0gsYhKhvj1cS+m/aedH9K1/8WSfqrkegz+pdb/RF9rp53cvDq+PTw
# DATA 7PjkkDLd+TySlIBBf8PlVbhoJOmTSbpcgkn/xFxgq8vEFH7KX9u0vo9iZRmnv5LH+b4nKWhgZVDlH5Tc4sKdcZmb++eqKuEUf8kP
# DATA Q79Dz3ce37hISLXwebVczrOdJ08uQRdZjdArroc7yU3izpmsAfNRXTAcd97hy73Psf5g7hyE+JF2zpub28HmmJN/at6zg71nLw6P
# DATA MAeeYrgq0DJPs4SqKelbE0z2X+X3K861coVosLnsWvKlf79CwV9VCD3faiHNdnQzBQbssGAyxJLcVd5SmE6eLinjonjTiy7hY91r
# DATA RK8huPy+FU7QadoYBcKHXDDyMOKbGvNxB4VXK/pguiA11OqR7y5gOB+4Cce5cbVqAXICi3AWXGamgugnhefPyJo2TbziPYrWG4+8
# DATA niFdXFLgy1wr0eBO5CJLq/bwDXpPz2EKUqxt7N43yMUebVqiGnU2CzrXi1goyIq+drm8wenCUe55O/IMzJ2PshWtzmsX9oIC4Pli
# DATA y5eXVPRNRkrYKZ0H3polHeTizWDuWbzL+VNIRqDpgGYpWU04El0ZbM3KDyZZytROFmgmLjH4PQmyOGvket27TsEeDLI32PMzKj6I
# DATA nhvuAM+e0XvQkf9zzFDm3yPsOJ6M3c7KV7B0bpxA7+JDnpZg76KkuJaqYGltHEytx5MwSbhsoJhDdzNe+Vyr2Z6xiY79KcraWXMD
# DATA aOnal936uRaec/Plwo2m8UvqCA+hvfoxKsF1EtNDVoVzuX2o9fKtD50mwqkZrnMruf51k6R0Y5rCdDFOULUuwVFd/XjXb+YduWdc
# DATA 2lK5DIjpiXYKmkYQURINKPegvUfmLhlyfOxaWkNjsZpVz6WgJRbpw+ld1DkFTJy6YTBf4gXQMl3+ESMl6iODsjsFdb/TrBvAa04W
# DATA ihoxW0bQmvJwuo9PxBGqhyWBNYZn6KCKo0zPeZJMk6Wbm2llmOfHBpCsFeQlcdvIqo+Q74NtxLmj6uY9vm+LLxl1QrPSjCOzZjq3
# DATA STyJ+CgU3kYAb+7w+xzzlbGwFuGQpZYy6RMqXy+kV1F1FgMurKgLmTspUmqpWRYVLp+7XKQruj9BzQyGsK/8Uy/qu7NlbDAdMe8x
# DATA f4HMu3cNor07TCz+mDp3wXFWRPfuXnhYtUovco1PKav7Jo7nAhxefgDMVO0b+s3SZfKbCDHbbhZw4aBYEac1pGVbS0Jj5h5VIL+z
# DATA 9YITN7wvk1v3xwzwwfyEV3IfgVVVXXWBnCRhH6F9W2x+5Tj1U5Udt9OhNSzrL/F175G209BRSJepRnhQj/WpqWj5lZp1gbrm5AgA
# DATA ruvOg5BHObA1KaoBDE3q3l3OTOl2ZccNS2RQofdJ+W5TlU6XwDnD3N5zGZ41JB3mQ5v9Phan89TEmMS5j9LVjCxNxxMpDRy9t2Rj
# DATA m+EtLZgPG+N9cyAI70Epb+a1+FQ6xq7kFI0dfbju6ISzb63YK79xflf/ZFdv+p2ykpwnWmYKioDx4OaJdtYLR/bE7oLdjKw/Xixc
# DATA b+8I2r25NxzpmgElXPzBS9B/6GvxNob3EWWbGJFgWyaKJzHatE+Bp/hUhLeu2OEciJBSB6V2vavrFVZ3MaU6vHppajmdjZf0k12/
# DATA 9bggpaVHnOqPZWFLWR5WU8yayKzDdDXh6/PQCT+5VYptsly3ONzfuLKPiwogvxPY72zvjDaVhRie6urBdGu6YrA5SqnUvotr/VsX
# DATA 4bVNom9T0JdlD8Y1+SqmXWW5rmmPrNYqz8sKsPW6siEf8GUrSe2WxRWXsLqrjb6QzP5fzzmsizT8Fsd4oP5Le9DquP7f5qA3aP3O
# DATA //s9+X+/lKiqzgcUziEXebHTVWx/VFjAQmcGd5+/N1e35V73b91/BXbYKzC5367xBlu+X6nXYtef4IPOpLbKWS72Ouzmy1BYidF8
# DATA 7xppuvcfZKbEpKvV7A353pbAEyfBdBQFO84RBcvaq2GNjHyEliFSiiD15x454uclFTJUyJtDVcvgEvhRBraPUn7k8maaj4mSWens
# DATA lpZPDZ6owix8GUhR0Z/A4pa+p/njJjsp1ndhZbPK1ZqcZMgVAegEgfNYKI+fwxzvUyff/5f3v+Ta3qqQ99/Bn3/58Jcf/vz9Pwpl
# DATA br7/9fu/xSvs3/8DFgLXlTwE/sw66Je7glou/7TP1Jlncj71EWXm7x6cAdUalxlQ6XEsQP7rB2ZAidOknb4LziuU1n2x4wdEpAES
# DATA KJMGz4k/m4uEAlkKuoKTbxJazXGBQTkwV/VZQlByomcW4orpQfMEHW9IM+eMD/eechyFfyZnhODO8WFywJZg06fB6UKZZGZnQacL
# DATA uyXe6JAsrYbyw4NnAd//XwqvXM+dsP7rD39BJIWV3OETln//8BdUE/7Df4LHf0/l5/8RXvonPjJYUkBfiMUCkY4hoCUAzE3dKcsE
# DATA FEyjfhcJJ1hM4cPdgzD/Fyw8/2sk8vd/C1SDsPyay+JjWXqgFKswPda7f/+PMJW/hO9/tRZeIhmAsG4iCwT7eQ7ui/KMMLnubGwF
# DATA lt7pUe4238EmvtsEe2T1dvMddnjXAM7duPxFJZeONVcujPE9QSyr5513DKWu+3ehBuNhKgUrxoQN6OI8WgJ1Msl6yMaEc773MVmW
# DATA NjeChYBl+NX7f/rw1yW7+G8qtbJzV2vuXH8kOn5fomEVvpo9fyLeTE9fuMkOjG87NWa0f/P+7+HLLz/8uY9/8AOQGczuXp71+GMv
# DATA LsSmCgDelvY/2Hvb7ray60wwn/krruReubgqECIllaoMFaqaJbGqGEukhqRcVaYQDAiAIlwggOAComiaazlxMumseDpJz3zoNbN6
# DATA MlkzX2etSsVOHNtl/wXpL8wvmbNfzjn7vNyLS0pV7umOO10i7j33vJ+999kvz44jAGhbYGEl+Ke2hF161OpI/U2CZ+1rHChlh6DH
# DATA auw/ffkb9f++rLDWSIoxuQvSb+wbuWRqXmNvlODqiechYi09J5p+cN3aL9QBuMnsM7/Zn5yOgaLfxCNxMzgM+DnNzOFscqquRB39
# DATA SWcxGzE5pS68ZU6J+IqkEyqnZx8IDM5zUUB2NUKMHPHnTIh/8vKf1d9/9/LrRM3wLzD9yM8xCwjsxN+8/GXy8XD+yeLQD+Au1lOK
# DATA MVCMKyJyZRLBAYsc0GtEcNBgajdu3L7SeeHNAAP4SckmYRFQCyQ6XEWtaW8ein1OQh8geVnTl/hKZMYVkd/KOLWW8KPIKP8eGeLP
# DATA eZEopwrnQEnUQtEZUWcmwVoVPUyoVjeUQnf3QIpebd+ISqypVcCZDuA3p8DlAwYJ32qBPHSgZaE2jl1LTiCc8MZF1tB21uP8xg18
# DATA 6UTFcEeMVIIZWFHwMO+0IOLFw8i+q8LEelM4dE2986JHEprALdl0N6gGtkCLFmeHqtE/TAF5Y4zQNE65FdVLLT6VW9BN6KL4xhkB
# DATA oTDQ5Dkv2pwf1Hw2yZlcoDSQlu6tvw1FGEVf5ZlxaAXJZqo4SHGwHynlz08FNhmOaok7gCN18pgcubNSLaB3C6oJpdLIqP8T9vpP
# DATA 1UD+BsQHJd+Foqd69JUiKz9FPvRLb0pAfFVfvfpLcRThoXM1QnpjYBeHR2cdjpNloDG5Z4aRq7UYVRUUk71PNlZVoRjdE4L3V2ol
# DATA ibQrIp8WBS5TB9NZU8mPbzjMHq0X6HOxOKmdUKy7ycwqyr1bxAuKd/HLr6KDV+OGtfoPKFf8JoFMW0Ay1YPfvvxXITcAjcodO2fF
# DATA gH4WzR2dSk1ExoesEhzNh3mne5hPRos5O6OnjQa6R+FbALrMC2L5NQ+tGQgBDAsQOAEaVKC6AKYuNChEqt2h5ovFz9/h9v9ZEp3Y
# DATA X6TRcekR5JWaBt72FTAxyD+mjtJfQQY0Ok6XahxbBJ21F+MO9jlyoohBE6RGJ+HlaWVxRn89mYW7PPhYwzZE/RCKZ14RDaeiJcKt
# DATA LuuYk2vc0fDc6dKhHigHEEbfXUwVOmCSQ9ezdvsShw8JjJFTgBr+HJjDy3+CgyYoqKG5X8ONBo+lFmEKLzTE4JA6FuFMiIHZdNrB
# DATA msqKoutaUM/Vl5fvM3+uRv1PxGBf/U/q718uWWkL6SS6LFE0tFOluBV46lcdIibVnIKr6Lva8jX+z7CscCdTy/rnpJmhQ3sFboNj
# DATA kzKU0HvaEGViji77ZJtyjf8Fe6/kod9J7o+UxDbsWSMoaLBzdKGjtpjJ3rPOEH2nlJHpWT1Mou5oNDklHaA/cXU9lea23zY+qey6
# DATA ut6+cGz5uu/2RJpHuOHQW4EvCtxyBXcmzMr4T3ja/gVOV9HR04IaeEK0nJZXgnU590VocqfYcIRPJSVMcvNuJ2cJHQ+NfqrP0EV8
# DATA WfPu80G/Rsp9d0WvX79+H3qEa6PO+aI7Qkrf53sKe8mPtW1jftwFjQVHt5HjoqWuYDxxeYIBn+JcrxaPKJQF8PhrJ4ViqBc9DEYp
# DATA +nEJ1ouVKoLX/yZVGPcpmPa3WhIaqVTq0Chd+AP9PKzASQT83ddUMth8pPLU/TPmQgWNpDpyFRRURQLLZQCiCllRoX8ImInEioOt
# DATA wJViwnrsabHiRgnMk5843m3R4n6nLDUlHCtNW/OgeQuVBLX0cDQ5pEQIdPUp8IAhBlkRdsqbicsyztYyxunKKgE4Fle6EhcwYdNq
# DATA Mc6wBn5waVHt9yKm+QIL3d/9ITAzsHZLEyNPbs2lgyiWQy5zFJcIKJcQTr7dDN7ke+NE0WrNI54UVGCSVpEQ2xw/vBT57JsMr513
# DATA n5X7DBmDaLX6rI49/X3kInfVbWUltR9ctWGhqrNqYe0betU06Drgl74nbXNkkwiNMy2S639AVZBpO+qXrNW8YskI/w9Ch82zIB87
# DATA 9wqOiulUMw6O4qdQD5Tq8WTs5NAnEIlYrV9SnZ+jnX/L7aAdct32tLLcnzitnozMW8zt058ZfXpD5uKpEfFD2F2GIgW816+baEBh
# DATA zSyKk5PkcNw4XABqS0H1+aCwHn1T82fGXGH1xARVx/LZawibugQ0JO/QAkARZq/YJp6osKe0UQAVCb/PlnjvEjPaO8vVjWbzhbrf
# DATA rV/R59DJZvT78P+D8O81P//b2p3bd/7N/+9b8v/bn3XHOR1KdaGlHFiKkUH8T84xDqBNGMzUDdYGeys6BZLzZDGnsogrooqAz3h3
# DATA lFdP/dabTM9eP6nb8JnqvPk1786rR5LrVG+zEYjchDzjPgM3ZrDMYn/4GY4oseVQzVKHvxZj/NtNIQcHmfKyjBWjnENgFRx2vEV3
# DATA UJemZC2LBsOwMYpU66FSyjYxKi/bGZAe/MOMbcQTGM/dlpjpP1E0QMcqKO4Nq6NkyR4or5JHhjyQzGvpoNWJbCT9YffZeKIE6x7p
# DATA PJTsjLAz80mSH09OzUZBIocbBaXZBfeEAshwx7DtW31Mlid8VU8mU9qdTkwiAzjiFFKOL3mX0UlwXPUDfdOy7p8NyjRkXpaizPmz
# DATA UUWrAN4if8reI/8Khjw31YkeGWVDWJq8J+zB/60uC/8KGragITQBgpuK69YWTeuj0wlpuCMbs+z2x0wTHDFElOwEeoxbr9frUvuY
# DATA tY+CWwXps7/23S7Udezl71znCuizgYpVN7B5p4sAFtJrmA+EycsnN5lN3teBzVmz7sP1xMY2MM6xmCByzVAfI6R5d97Y62w92nmw
# DATA WSOk43kH3lmfWSj4h8naRLHFYmh6cGrjrxVpgZv3BO+2A/Wryo753/CW+qWaR3UlpXvnr9DH5regQ/od2JdhWdQ19NdqZoM7+W9e
# DATA /ZTs73D7/hfyQ0SD/a9f/cfUBYLs8FzzVZVn23GySOFR2rT7EeBAKRakmRD8c4p6Vf6Z/BimZ30dEzQ+V3ctUOvybKgHeMUkuAn9
# DATA VP32k4DE+9W0ulQ1oXlPHYEhdwrluvEc4sE9gOwF6FSEq+xAPUFtb43Lx6GwOasA7JGjCajVNdHJmcQF8iM25CoQeT/tPdz+nruf
# DATA jO7UFNnd/DgsYt4+2Notebu3c9+rv1DjWp1AwrZDqvQlbLpfyS1JNnKxKeOOhCX9I+olH9GpeucdMnAUHp5LDOwf1H4n5c4/4pB+
# DATA kbz6cyJq4JJbPiB1nND7+5/Zf1dPBHykKB3am0GB9Cvw4FWPyOWtJhq4u6YECK+VXyaQv8M4eXSn09FZx6V29A/EZeFF3mGn+pKC
# DATA RZoFeUNQjpiADmmSk6WByh/QOW7X4flOZ/fBzvbDz9VZxV9qe23e39/ZNQ+2dz7aefhw51MGU5WXUD4fqtgRng7bpmNlrDlnXhx1
# DATA 1ESaTjGJaNcT/YSoQ9vZ4SFB1hYvUxGTJFEREaV4mqnL0txfkpcguvr8mt0NYFcAAWZfJyC9VFzIEI5bLa5oXHsR0LvYrMKUEzaf
# DATA fWuHqyeAEBywLfLo9+djJYqrqCrvjZR06bTMMTzmSsH+ikLzAQJtZ9iXIO5BdEGoVxO7iQyLlA6YVC+DPjfDdTszaaO9oY3uGN25
# DATA vBVmDA2GZ9aW1puo7yMrQl1L62SeKCuaUUolG03hgpKbT4JB5gAHXeMxAABtxGfEkeiioyDHKqe3zIS9XqkOx7olRrISVK1eBXWr
# DATA Z7JyZzH1mfNUpxUkmv+kKOQ/ogSIroO6bfhcC4zhLsmkfGdvHP4YcZ5tJ+1Msx0WomlgaoI5NCFEUII21WKssV77qaFAAy8CiYwp
# DATA 5mcVeU4JZUglviZrRKIYE9gQfk0O1NZsglwFXff/CR0M0ZcQRW+MJQlF5jr1sA7OsPxXCijNJHfhk4MU9AV7/NC4pTLmcudYXQv1
# DATA Lc7E0wKpcLmO8NTmwmrus0AGxnf4UN2zAfeC7930EVrRmjcpBw09oaAj7UkPFx/3pqgqaEAX0f6opp26WNIuf7NQs6Ct1PB7qi7L
# DATA p5NZ3/xWN4nlK/e3Np7iT6XyxDV1IeP4GlZUiQN/Rh7wxCB+ghzhNwkupBJEOG4JRPVXf4kmp38tvoAakDGrsqjVoO8Yq6eXqc7D
# DATA g70Af/3JYgBIr/Dn0az77MSmUXHAhYqWgvGKNE6aKsBeKRorBgMkO4Px8xqoZDl5twSo+WJwxk9N1bGotO5cdR4i02bpH9c+aA5e
# DATA wIocJE/n7beyD2Af2FAbVSNHz8DrG63GjX+XSjIK6bIHoOSuca2EEgRSVOORR1fhBQHWQZIAU55CRpNOE7oPNKRltqKu7GjUfZa3
# DATA sMoSewLXD//oTMg6ETJmV3krbIBfOVC76nOTGl5dbEEFDijRSviBRN3431zneDRA2noNFuO+dFY50oF56MCBnzpgF+JoM0wwAq4E
# DATA GnIROUcN6mhQ+LuiQ8EXY8IBk2F4YOjicMfD4bif4uVAvNdgcFACbqH0uyAJu/ct2g5g5lJMC2o1AfHVM6MUeeObaXZwq+0/WWtf
# DATA eewcYQERROc0lovmOdV00ZxNUl9ypO8mM15ZkQKnimh7lL78e+Yg4MT+M+S/LLL+ClQCihCRYPuLRPcioStf3Atx+9lw/MJJVkT7
# DATA DYclNzG+4F08nU1enJERh06Tw2rqyRdq4Vtpr9vvn6VWe2goRO2D966J5LiN1XbmkgiqjqhE7YOgLNvpQWMOXcVbFd+YDCdkFaWd
# DATA 07HaNxMEYacPV1xMN5CDF2NLTMYxasLDY0JiSMiWdG3UvdJ/YXgG1Py+SJvlIsPx7oBZowBeXJOm10NL52BSTrI/rj3Nb2AOhxk6
# DATA ITzN38pqB398T1Hc2r0sAEAVPj00Hk7Jif8ojoALQFNHj24hciT9fbtNdDNmB1UXCpTp1oTb9VjCCmmqpRMyIjUVeEcA9QGeQYRa
# DATA EsJeklcJ5WskRvYdBxdUHDDui+oMko70PKV4aqoEHvHfuqZzXVOY08kNEQSUmiMKFZQ9oe8jblNjlFJ5QqkK5BrnqA3GqlzEAuz5
# DATA W8ZPqIGbBhrIklX/4YWnosF51KiE8CML947MkZk7OnHeqcvlp38A0Qh0JCDn/BzF4F+AxIui7teoLPk5PfkKZOLfocfNV4oq/Y16
# DATA +hsUnWYDiPQZEAW5J6/iSLXgKk4BR6gWNW9e/XVaDKloksYCLFQ9EcrF4LZBgpUxb1gGAmy8ZbWi5kiqx3xPgspNhiyx+ymvU5Cl
# DATA KlTxo0Bm2Dh2T1Z5oNpqIwaw0ccG+fEwo32D04JiE9h8kEYN/io+/xwhd0J6W8+8YLR377zzTnEDmE7gQq6I6r3OD9sf6jgmsx5M
# DATA PZpyriOrthKfFaPtYFFMNzR+juB54OWB16G6zSlj0zku2JMXS5AYAR9ycDrC35bdjEKgPVPnAf3lgBMf2L2GNgvbIbjX4gdad+cJ
# DATA a8xUCB0PJ5k4GIHHehK4lt+1YQ9F+OFsMka9Ds2ouv3OKad8HpHrC4J1eJ7gmqI+NxN/oK+hsCTo0Sg0iJrY8ZVcGzZlj/zp1y9S
# DATA 4RyDS4mSR7Cs1Be4dUBXbG6pthuoVe2uIo42QMxQ91mDj+1Gco9gIX1C7e3UU/5EvvxOsn88UBw3nyd618Fp6i7mx5PZUJ264fMB
# DATA h8+OB6fQqXt8KaOcWGS9nQKs8HwyCTPHHGkj63Bc1AXUB86GzxBFuOUeL1wQYQsy4am07nVB13xfpsj4gfFiJw5W19sE+6uvckXX
# DATA Qro+mbugalF3NXrfc1yQonRG3GhtTeeqmSat24ULr2mXv3iLFsvo/M2BU76NoRVQrT6kYNnCXgFBZxRM89Ag/hL9sBi6KR8kgopU
# DATA DPOHatevYii11fPxYxQAGfCSH6nD4YVE20rsCapzkIY4U9DcUVrnlHG6l5rigMciHEeedBoMaqZ4IDDGpOW4N2DHMhFq4XrNsUtE
# DATA DYrqsbLXZHojtQElGjJzqGSh2XQyYp9GfKYWYBW9ORbsJOvAy0oNoo7tiGB3HnCae61cqyc3hMYQDDzDHrpQMMqP+x7dz/c0mcQC
# DATA ba9NJJ0h+ZVhDDRWSW/bRvGJmI4mSKWEimuAQq2K1w55EGOPCya0ivCpAMXQ7Rxov/XDyWRUk4iH/DcNem9Oq2AIB6eN07MNWwWF
# DATA GiTezUQ3j5810RlJyTODKfxRo20kLdI6wN7YpN0P6LW/z2fchaYZjB1wziPOL4SsAZ0EYsgCNPy0iLOautLe4G39kS8GetIM8v7g
# DATA ZIEMYOWcyp8wSVjlthtnJ6M07F+tpAJMXtqYv4DDQK4UOG509/ZLZEHm5BI/ncg4Ap8DmE6jNxiAo1VoeNI6YdcEVQenqs7JQPFK
# DATA /QB8QlBGlb+BqfDv4RihbuUjcrlUnGI2OO2ORow2foO/HU0m08Nu7wtZH+ivO7MBzaJjtDW6ayvukANfTb+xqSjPphiVKts2rAQO
# DATA FTCdGiUAdgrxNVVbQK61qhtm/g91QfO1QPIiZi5Zpi24xqG6WpUCDbYLKQI+KXQlA/iHv7auVHZdnLsB+gFEuo4p2uwnxvIEEw30
# DATA WYs6SOxHk0X/aNRFdNL0WQ8IQVbRNeznBNqFOnzAhTJgb79FE/A/JvsP9woGpZZ6MusbAwxbMisYS63hSW/NylNivzAzApkW8vmg
# DATA i/Y4uBn0uyP15evNwE/IrwgsF38Kt3S4xvvj105TpkuuuQz6vKfePdLRFaafZvw15zyZ8TmHKSudD2wXkY7EwJeP+39H6/6XBBaF
# DATA I/5kf//xHkDhwB+rOP6fo+UNYU6kjeZLD1FHbw4w/v8cnax+ZmKJiievAIIPxlpxeautLmhLvmIb1ddla/tVaIf68tVf+N1GOx2S
# DATA SkHP4GfNkFWzsemHrweI7JDHlEXvzp3bLAK8mHXPoo1IWk2yuPy9pKktKsytvWub04DMdie2CjcymSnEOuCS+aX1mmFb+Ikext7m
# DATA w4/29jc3HnZwx3Ue7+zua2mNq5TdoDMWabEWdlrPu30g8344r7xx67OmZTdvOJ+oRd/lIlpKc85oaUfDI40uqn7b1Y6F14IwJ2JI
# DATA PuTRcTYl2b+70yGuBMjfdgfX7T678HEwsDq0bt2u5j7092TsffXXycbjrbpzsgAYiJGCvkw+U00GzmUWG4idy1wvkdjWgBkp21N4
# DATA u4dBVDURUf/t/MUqvbDuCf/CaE7COcFQwl9L6sqUkOjrnscDeIDu7oChvbt2qQHY/qsPq/QxSuVNzHV+3J2RRWaJHxO7McZ8klBW
# DATA c+5IETcSqJV8aXwyIrKhYxyxL6T75fUVXpS2t3orcODAAu8re8mzA2iirZQOxmQEk1EzvhyOu4YdPcm1jORonTYq+IMZ3/roVK54
# DATA UWTWqURMgKz0yQxTaBykauwHa+3L9SVoTc4yrNUDGmZYF68kebQA4eKSmRtPoCbTlddL5qRsgEICoAVyp+Ug/KLtTEZ5p4yYtVzO
# DATA +M8WCS1u6Cn1aWokL/8BRY+/RO/LL8E2/QssTmHk5DCm/W0ASfdr/JSes+D6JT/8lYGWoynxrlzqIdpA4CUtU6pnwd7TWmY23DuL
# DATA Ec4dsT0Wgh5O0f+DUed/JqeGfJMRR84665N/kGABQOwXU+HZRw/IuZBP3KoDILwk1z19D4nrh7MaXovXJu+ArzLFM+UyEYS6naMm
# DATA Bm/9FAGAAOZa04hUrClvOKmaOvVE/Rfc/2n7N+1d3dW6kEa5mZxfYPpLuE2Zn6RgaSYHoFycHgP0eFP9QdoARIulgXC36Ed2IbDN
# DATA Sy7IrmBRi1/D4rcRmTyIJRgr7Poicbmo67keLhEzyYhmfRMGL+ZOy0Iy13EqS6oYHsXGcK3l1x2T1qCYMzFeUDUqi6CKj3gFUs9Q
# DATA GbYsVHZuBy4Cw0nQG9XFkt4U9UiD/cOnH2LHWkHVJDBuQMda7k4gv4ajI/U3WGT4yuByhWtxys6ppUKZAVfo3HTeYcv6tKXRxLbS
# DATA xVPDKAmttKuKVsfKKyGwUD2ttCrLbjlofizTGd6HYmQl9WzYB4xpxbrdqEXATGXGGSK4ch1AGLapk6y9gDJ4flbJD6Yc4J5Gs+y6
# DATA QfXyNbzQsmk3msGQqicdQQiOZoP8uKYhJkzv676MVi+xnvprZQBcyIG6Q3S25eoT9XTHq8TRwZE03Y68FhiCmEKgeg/tl+htiGjC
# DATA w3EjH8w5+08t5bxRZPVwYa7Q9yniqkjZU8FBDS+cC21RMM6IrnkcSzjmcfrGpAAGr1Zyg01Nc45YIBOCcbtqj9x83p3dHA0PLd77
# DATA TSUopNUDk/4vo1UxQgABtf+M4k7+kYJBDSpNobve/sM9JT39F6m2IWHpF3jnknLYV9rlWP33P0p4SJxjbcc4J1/MJjtigsaJfC+J
# DATA y9ozqU57bzCDdMCqDM9/s3BqkL1rP0y+WAgYVTC6jYY/GvQ7Zrsc8CYoX9ByfxVvMMQWcQOIpL43NdXlDemMOdgva2053Mh2uijv
# DATA UmR7l40RcNfE3myLnMsQLSQmyqk4nFAzdPe8FOxmRbvc/B+gEeEmLdQUPzA4TezFaxSXegfxvJqQR/87490LF2b78oAqbHtuwVAD
# DATA sgNZkqtQdxsnnLxi5Nd/8X3RMPLxL1DV+zUEaOhrza9KQ8T4SN8jTzTX3ZajAArm2kml+eLMnoJl9PvAUNF2tIqDWwQj5lhMzbxl
# DATA 3nbqaN+3yMw66qj4GvE6e86YBWZlNO8LIHPLaTCFpNnYB+ke98Dd4o5F+REO1qbREVv9wQCsRCj2lO93VjGaD7nZLPAXJZRc7CWd
# DATA hUtF2prAH7Sh/czZK3CjBRbAESPx7eWjHTorx/2SXq6qx+K4cOZYI5ypKQ3fFtttWYjGwhsYVYhivRvBKuvyJZF+f9B/DBsUvwM+
# DATA 4JUgK7/aWK4QCqUPlnhO1BMhtQyPLi3AFazarnQ/ZSA4z1FVp1b4n8mC5ukkEKIakRJCTcfXVVj3Lxk73wWxCwxO1rAUGXlswP4b
# DATA LQTg545+FkqyR4tdQW9vUG3akUJImN4LrCe4n3gh9WFgxmX8U7BpL2tLYfde31kFpXje0viXvZfogykFpxo56zfAE2XJTUVcqIQr
# DATA FPhuGrSLQEkt9BrxZXPNyK7GY4kDcPR/b8q+A91YttFMraz0KNewXEHB4jpb60Stjj+4WVcnq95KJGGWvgPiemt8SFSNOeOoxww8
# DATA rcC+V6+8OK4zSsFKeLoUlNl03+tmFA1Kb0vRCDU9oO2Pt7Y/62xvPNrsfLKx90kWRmBEtqlD7RFrLlLOrWg0eNbtnV1qJrWBqTPv
# DATA TQuAOkLLaVTDJR4aoZY6VOeOXWlylsUJBxFXirNgxJUf+fCld6m7B2yCMQqYlbz6OxOFCoZGp7jRqH+FoohUomvNuh+OwbkcUZn/
# DATA SxSO/0x6M5QspqORNDZAx4gZt9cuM53/12ndVIzeD3h3IXN5UcBWbCS7hhDtdJBqbNtbx7eqKt8qsR3GTBkQosizukdiIopRvNjj
# DATA tl1+jXGSE7Brb6rPHFbiAZ3DowNTsi1nCvaeni7yEc5CZRQx4OXaKJQyPfZN3HuVouhWCZUbWblYPICp6qLmsix4F2tXgsvNwbx3
# DATA E2u9CRU1+jfX1iL1O2TbtlHoaT6UKG3YlsOwSDdtYwHzDkBadw4XKL0jZNj6rXfvPR1fQrEViTNF7zJKpMpZo8jnCilQNMJUvWB6
# DATA RweutI/edYi1WUSXa2aSBAxtDz0xy5bFWWwov3o6OGSYY0Pjdx5sdjbuKxL/eGP/kyW+DNhmYCkMlW/OHoaPuGM2ICjKud3GYC8U
# DATA dyG+U9xZg7KxoE2mSSKQd6lQVCdDoKVYaXX9PHfBj9gwDcnoUrLj9ENdB3qHxwVPMtaL2xDVceDY+IG0OOZyJ5rrPP1od2d7v7O5
# DATA /aDzYOfRxtY2KBulb4QY+eON7c2Htph+Y9UfYL2Ha66Dy6EeepNIwV0ArqGI4xL/h3bm0FZowbu06UGHrgLsT+CTFOzltVZVxwR3
# DATA zg7SvScfdh4/+fDh1n09FbohDKgNQSdCmbIobO1gTPENZl4OXKMXqvrHSPZQ9XPafT5YjUB+m8i3FSGoBns1snGEx0d033BBbXWU
# DATA 15EW4ejJO0xLOqp57ost47hWTHoKFjrw52uHorl/99Ydn06mEYfAOlKUpQ5roN0tkgEjsmNW0n/XvVKy/0LvSptbotSLMDpatzl/
# DATA uKZnocbKUWkV6q0urWjRDU5Ox4O+02AsQElqzdwv6vFjktUdW2o7EwdhCfrWlUlYjAC1V65Apb5NMnEeoWbNElp24S41b7OAhD7S
# DATA +L+FCx8vDWGuBdQH144cbGweF4EM1lx5/TaWL9Q3wdlcYmXaL+okBzGxq1H7AD2a8FeGW4m+j8VacamVQFWtyTkFjOoeYNwvBxgL
# DATA yLQHxkNSMAsv8wSxUBFvzHXy9iHPpn5H8CTjeVh0QkmwMl9QPeTX1kqkmxIZa42yk8pABzHsplxs6y7mk9QP9n19bxhZb2EYkUwz
# DATA ysOyBY1PmBdKhBXrsVUJKUIeVuiezg23dI+vHJ8RRB995SZz/8W9opuThsLwFEWpdefTuxXl6Bb+V9x4Wo6RXzECDqSjf1D6Bm+V
# DATA lu+7EsIfDWbz4RHQVN7krZpD7+RhyJZsW0MeSpvZE/sqb6V1hi4ppLKWkGTWX9A5VYWu2bKax4hTqJ1Gwh6qXXhfV9kKGsFoRTQx
# DATA tLijnqc2Nl0+BqkdR+pWNClIDf2JiZHqzKtQ95Fc+G7c4E89soUzIZ3GZbBxLT1ajEa9Y3ACmg5O4ExNZ8PnisDhz6wwKjbicaL+
# DATA cqImK/uW+87v5PDaKQL0jCFn0ichmKSpiEFczO8yLBdTkvzNutbqVCAOcDk0fyEQ4fyM2y7k1xkBLGDYoaekJwifjhmSe3Xm7AYl
# DATA n1xRRlhW0dXEhaLZi92EiwQBuYxtC8fFvSwPYLZf+hfmCmO91qrQ/4hLK7VqYzjogWsK5VY9BNAI+NQXqD/xPDNFE/pHthLPXheX
# DATA ualiV+rWfbqa2F3RChYXzpcvRqno/p3kIeLBUTqPRQ5QK5BplPhEnkwXh2pEyZPdhwlhxlMmWYZ1I4xeNcOzQZ43qmmlKFz/2QAE
# DATA 0BFlKB0zCeDNSx75hZg1/NkSyORCyMIisztX62V4GvenirdI+ih3hK4LvX60OX3z0fbGpxvfB0Uq6MfU1FH8UEzvhMuiG8kcVFhF
# DATA GSqOqGir84gQSNf8fWnHa/6y3Pc6LNT2vBUqHalINXApjU1p00X71XPoU1SvF8g3aJtdEvE6BndtWJ6ptAD5OkpgzUdZgWu/T8vt
# DATA B+2QX3u1ISMB13QD2sb4HrZj34G8kohrY3F40GiuTvhwZtGSWCgm+L0Xc4a5VJz7jOmABWQy9YAXCoX5gHeIebxqssA4kCPDcX/w
# DATA ghBHstg866GezhRNsHA8noO5TBtOdjIPc0gCaEnsoaVwO5SQkCESnL6YQaZ4FWEkdvjbQf+IFTOY1ZTekPNFDXLeH3r6HeSNCqvK
# DATA vFOOFcPD9GpStKFRysFUDefqzG3NUYiV32U+IFocvcd3utIBeAZ6ikT+uOcOSrJafyN0dJmLmsleTih444RwBpwwXXS8j2YArJH0
# DATA vbfIokFTDbdwftuO5VnOY2SZN1yA9wRxX1ODxNQbrKpDOhtI0Kb+YJqbH4eL4ajPWFfqeoFqFfDWKwEyvVE7SFf7nCSBp4kiVKhK
# DATA dA1HHegNSgjt5pLxJijgtkWzFZXeiIl3+2dlIEuMVzngeCgd0FYju0Ax7Axn/TyArGaDF4PeYt49HCFW1lYaTWwG7vCECYY7y7TU
# DATA mKqdBysD7dNko2VidUracCRQYIkwjpcFZgjKLEmmTq5kdWZQBcI8IzYtXENNKKaDrFOqXcbjAcoyWcxbt9fWWEVNqSDFh3vmz003
# DATA 5+NlXHSlkya56EoInOTlr8j9Y1XH/L/6adQH3ALo/FKDlVJeJvYu/2dU5IAf+q/VUce8cHhdZMqn5EkgjDIREsdnFic2IKpH0ZNt
# DATA uofDoRsNaCWhzkF/FaqlGzkHV2bR3DJcH99RRCDdBog37meR/RqJv5NJW9TBhFVt2257sXrYrI3US01kWVaZh1c0sEi+LKCvON4U
# DATA Q91en0tfjfPOTugEKi4o6WTqmmwk0Rr1MZ80jsNnZB/SiChe38ndw9/dNIiCmJM4b9B68VhiOfAk09fMmqvgSjNHOSTAN12UyeA+
# DATA YwK/rNcBVRCB5uVhMHaqTYwT88GgehuLMTq8nwxzuNV1Jl+0lkHFu7INVVMXALyMuet1wmLx1nX/TijfEZHtSEooceqk531mk0TZ
# DATA ri4VkNzobkscWi45iEhv5HRB0hpzJbULO6hDrk6VglZxxMAtlzQpwkedk6aDHQq4L7dHDtpZZUfjqIziiHuIxoSn0G1C5vbiAQiN
# DATA LGPGfTE4kxmTLknIbRoeEQ5v5rEK6BtDLGirgY5C/Bf09gSW9R8cy8E3f1qtniFAsOYDKpGyXUBrLlCuadUNXGv5ZKFqkFiQu9PJ
# DATA CYbIFj9blhWskYAr6suvEA1Cu4Zqt13I2mjCPhyrzZUPjCNQXYa2uJ5m2AU2BqK6kkxcHiH1M5Wz/aMB+uTOtDvULDIwDiGbsw/r
# DATA hMpMhR2U2WUGDk8dReKgTYhbkPu7eNltsm8WyCj1sB/RyYH/4+TAN5goucbTTjTIuaiWtSNKD3JHmLMC/FxPedNbgXoi54Bjc5HD
# DATA i8dZQwRCqi/UnMqSkFJHlrgILjrVD7t23SXVggHSjsyys1lFI0YtEWWKulcoU9WNlGcTeToMISu4lWlA+Gv6vh8nAKHYFBX/WCzS
# DATA wh92LQJ1TTUFaCvZkqmx8hfZHaXcVXf9Dy5b1evVYaRRt55AqeSGXTniZpuzJkhxsLhpn6LFSlL1npwZjLhkEPQK5GD6/4qvotex
# DATA usWOBorweswqNjitFNI2UkeGdzGAmy6jj3Y383GDL6I47qycNUc0JDPNIvR1VsHGwMYKsfMpYEN86KCOuZ8Z74BiOHaqyR+p0cd5
# DATA E+uXi1ZLydMp+kr0s8CgWjQ3phZ07OAfV5gq99PXmyxd1xubruXnrEzcLsJtr6gsjcgXJoiypV3Am9HbMmO+Q9A23oD1ndjRDmIu
# DATA KrRxoHoaq5N/6LyrVNqqrzEWA0vdtMGXWKbb707njLLvhWUWphKrom0ozGvu6GpNcnNOT4k/aoI9SVwcIzuxdBXaYDwxpQjqs5iD
# DATA 882D/HU5PqKoO9mbWkbSbri6Dig2T53kRZELcLDdQi1Wmi2DsNJ6rsBjujrXqqoXM9JQdbUYQlQFWjFXoDOCqs8toiJdTFoTERUV
# DATA lW5BTZ1R92yywMhtRwgJ2WRFWhKwykKpJHqXgiVdqbaMfKP4UH2/iX8qLiJu246K1r2Em0zKhg1VSqX8mhDjbFA7L0Trs8e0Gc3q
# DATA 4S1ILKGBh+lnMP8CWNCskrPWm0HcRJWm1zNF7h7p+1QVl1fy4qwzTOGj7lRen5YlTch0lt3ng9nw6Azj45kUNauosvima5at7Xmb
# DATA xlRdjgq4GW7prpKRkV7bzkgmkJUo/S13vma4s8bziXbFSeTo1alzVcfHSEsqMgg7AVUuY1MPaunN7nR4E7Ij3aTcHSl5GUAbtC9u
# DATA akTQKWCdUcTAaHjYmA3+RInI8waaETv0tua9Q5b9iZrxkXp3rjMB9QfdPqewwqk9maiJmIyHvRro+tdvEcbi6TGkbgoKvGc+F+oy
# DATA X3cC1jjucAP+If83bfF6OwNVhmJ1aubyyD2bbcqxlXHlTuM5UnBPEKsWuHGoCY5/dDjpn7npenRPUYlXW1+7dSe5keA/araKE0R5
# DATA ydWgXoGMFXmrU75Sa3B4y0of2JK8a4f5w4k6PhvgugUGrTqig5QklCK1kdUwoaIQ9Hto0fvSJI8mt2xC+fn61U9f/prQW77CZNAv
# DATA f4eR978AJWLkTuKtAfMg3qeokGqA/bFMw0UpxQgWTEnts0GYbB2d1hRjVKUSSJ2d5smTJ1sPGr7oWKP0LujJBpl2sf0eB1XdWbuT
# DATA lZGF6psvPujazh4Osy6mvO5OhRoGPvaluW5ug4TwSOajwWBau8WMMq715aQQhIrwWw+Yh/B7tJ6XV/MnL/9Z/f13L79mEzBkWiCs
# DATA vjDLdwx64dcmdaXO1kfm2tcw+14Tcs5y08D/anGHfvHqrwBAwk+uCaOL2etDTlcsdxkr9LcmeA3zKYBjoRuBTWyPPgmKvpJCgII3
# DATA QEueelpz/KxBpjT801FX4xNQqNpgq0jFupdppOOm+vIqzLQ5hiraIBWrAJvVKjFzYa63hjxRDc0c4mab5KizHDmoKoV/NzZmzxaw
# DATA fR7jm5qQb1udTn/S63Qy8WUDfC67/EktNT1LwbFjAh41rQNt1DI2LZ3XTnotaJcFMRr1azg+mhhY2FiD6pZJcfwAW9d6jJsMOL0S
# DATA 4/rSMhr/1koqTndRXuFLqR/LxU7LpdUqCWzVSJ223qpRSeWVw21x9YR6ZusuyilToS70+snuFZXhhCxcDGvTEcAdMv3l6EtsPj5Z
# DATA zBfqJnvWUUd8tMiHzwedZ7PJYlqLfxzvlC6lhtPt4eZLSQswV2sKsLtKlGulTgaUtGL94BNW2sQROF2VtsGjhbs/443ktTCR2PKp
# DATA dz2mokMtrUQNRasdyr5243ZgA68O8UJk0zsAfUg9KxSbmDInvibWDRDjbQAP+6lxWfwHSue1zKHR44mL5V7zSBswOU04QAIhIl2a
# DATA EY2bHBDjc6bHzXGGkKCRHGfcXiIoQ0KNlLAX3UmJaTYE327Oc4ef0K3eHQP/pkXgH3zZ51824pEfGJQ3+ZscB/G3zJ4UJr0DIc6f
# DATA ez8Dnq3WQgNF8uHZYi5SUDGrogBNTf4lyZesQJB/mYOQtKlHvfF85IggjjuCxy/pWkeEewIsbpLTxQu1hegcSSnYa6mSuOBs16HI
# DATA Tuf+7ubGfvJj+rH74NNd/ff2zkc7Dx/ufFqn1Ne2Gbrb5Y2jPjZgW1UjOk3xagctuAIsjqZxBC9q8J86P3m4c/97nc3P3GuDK+1E
# DATA AqVpz+ENrb84UfKaVEwt24JaxVRPBuMcYhS6eW84bLGnMVhCx/PWrQwECLWwHXQq7XRw93c6sHs7ndR6aOfDZ+PFCS44/NkdNfa2
# DATA Pt7f3H1UT+zvT548lt6F9Jz+qVEF9WTUPTnsd5MbnWZCTq/DeU1fLh1BlSQaKVfW5HXC3DG+Nzijq0TkVkXi896Z4qInmy+Gc+Eq
# DATA 4AE6D6gyg+5zn0M7cJ9zS54YnumA0pf/YK8a5jJp7h2Bt07U7XSJqynCi0rIMwHN9DsAY1LU7A/+7X+/x/+ddGc/OlQ0aHr2zbWx
# DATA pv53984d/Ff9z/v39u0779zVz/j5O+/cvfsHydq3MQELcMpXTf53uv7fuXZzkc9uHg7HNwfj58n0THH48e2V69ev7w66fUU7cHuk
# DATA OYIJIpoOhkygFidP5sdKmn52HAtTVOUbqpYV5pf6Tqd/g3kUKBZQv/5cP302mKMuhX8CHttoeKh/AkfRf0/yFfSZgku5KqLZMty6
# DATA dJGZaUxRbP0ntKn/lqod75nTV1dra54uhn3qAxNf3QdUMiiOMen2FZPqjdSAEuMWQJoQo2YwV181aNbJKPkFoq8V7+EExKqJKURj
# DATA DPvqRUvE2pAHFQoTHMhnQ0JWpJeyryinpzJDF/C0fN4fjhvDvDufn9VCP093BOkj8mVORAihqnY2hEAQkvInY0yM3qUMNif6+2bi
# DATA yujcJV76Bv9bo2Ejv6ORE9cajqeLuX5ppnd7os3KvoodlGz6HWvaeWgU8UVvOly8BndXvLUrCWgKpi8Qb0/yZ2r61XFQW76ejAen
# DATA qo2l8wMNm/rVHz9ExNt7cHDwuBxRQB/qOiGI0g5mYzq0Pex0huPhvNPhnpGifvKF2gipg41kDQ+kOjERrdBXJ0ahkfeOlTSg/XzP
# DATA yQJioEoujIrVhsCCHbYBJ97+gjU6Be8g/KUmb3ZGfx7Nus9gM0QdX705eqKede0coOw6WczFGVDzberWNafx8bRaGkgGTVi292ag
# DATA 67feaayp/7cOgx1BrDWUgR/N5np6UaXHu4OTyZxpXa61OxShQ0vbTbDiZG/vk2S+GMPI4DBAiVQG8Y2OGriW+BcuKK1gY6ZkveEU
# DATA U4fwSrtf8T5ED87PVj+azE67s/6gv/p4NgGn2cQup3yr/oJ3dgYuaO5s6sIKE8QJpC7cDlUyfIkDCqK7PX/y2BkgGFSdgRGFHdrV
# DATA DJ7oGwDHUDjhaAhLLeYF/IynGFQtgqNvsjvejRtyHp3crHYx3L3AZQ/SjYXq4Wz4I8aiAGXzhwN1sZ4hTbOf20tfdw4Qr76/OBqx
# DATA ChEz+aOaf6DZZR0+RroI00JrIu5a+DZrcNksPo77ED88nq/uc4INd6JerJ6enkLsz8mqaZUy3NgWw5l13DYUDxkoCg3bagZxybXb
# DATA AiMJTurHm/tsWV/PKnh6q40S7rBdsXtgfsCCi1sHJrAF/zFku2XItwM6FNrD8Pos9jVd05EhaPvonWUGUo0OwGAujnny9i1tnBQ2
# DATA yiITJWQD4Yqy5P3E/3aZ5dAnXiDC6d4o0jJRl9rZs0GBoyKzZWFn1T2JucFfymBo/CBJgoha+sosxu5xkjV6+8urGWjcnVvfrSdv
# DATA r92C/9yG/9y5IAxb3rDvJbfiTUuznqIh+oOscPUDbIhlC4ObOTnqDkeDfhM5RqIdwO0gMhm8GVmIWtReWU/2afPGrJclk/d7nxX1
# DATA yXiAumSemHtgQgbnmRNVtJc83tnbh12BHrN+VCt0Tt3uTqYUJmcNc0KBgm/qSQ3xKo7URp9njl9JvhjBIe7PG/rGguiXXtV1KADP
# DATA fqRabyzmvZharLCyYT4BwtqdU2UNRtOopT8A1vvW2lpzbc0LmqG6GvMfgVUqHnpomuOyulb6phXtMJ8v/qKb6xI1v3TD9jmz/eWu
# DATA qk7/QNiYx88HMyWH5uADn//JotsHmW4y76LyuAWAPN3hmGxQxjUebn4OiydgArx2kjeFFkcFoAvfZWZqVhejEaYrqs3Sg43VH3RX
# DATA f7S2+t3Oavv8dv323Qv1jRc3XyifksjbnwyIWR8N5yi9923mp4TmwduYs4H6EAPmVnTwzSLvnHSnKKDQnQgElI37+1vf30QDiLp5
# DATA qbsTOJClD7b2Nj58uPkA5bDhibpP4uOHW4+29unp4MUU7IrwdPOzx1u79HQy7hxTjlxbhclaa+eOXZlMOjXbu6UzMv5iPDkda71A
# DATA omsicxf0tA7tgIc86IBtk8CNO1iAkA7XsrpXAj7rzGfdo6NhT5eRy7qWvNeiJuCP766tvbP+3e/eevvOO3fWvvvddX1rwVLYg0ih
# DATA ZaPbGqPndsK9UHt3ATfY3Cwi+Mg/O0PZLDKyDuzeeUcXo0Gk4wk9T7PGYjpVsrBF4dP1mRvK9k5nd3NPUV+1lg82Pod/Pt3c/B78
# DATA +2hne/8T+OPzzY1deVkpWqhctTaZQZwBNp/YbpH/WHcGhw5hHNpBj4ALYEPSjG9Gb/t5z9RjwBfgs+Rw0JsAAIgpKI8Bp9ahHXcA
# DATA M3mgt2S7LXerfYwdMrvbGjv8xne2O5/sPHwA9Z/liT4D99Ae+ZyOK/C1PmvIzQ0O0O4Hp5aOWAJF3hWGRuHnuNoSvecHg9lEMdDu
# DATA OE8g1BsPLMP3SFLRSDZfHHcXOQZ/9HqUMOJE/U6ogYQPeMO54MJmfr/lN2oOnJrN9SA1A80z7ilLYTT5uIgHB+LCmEIlsQfU7Cqd
# DATA MxeZm7fINblHPN9Df8l29dzSpEOldt/cs2BVydFivsClGoO1ME/QAdvqleT1OrZVrTUQul2yh57k4LFGaTyVQJP8SC3uPSUvz9W1
# DATA nrp40j1LVKtj4gXdEeKsJPkUBH5NO7rP0C15xWHF55ZtNdlrXm/xJq+Boe0bcIG1cgadB3qVUiZCS4P4sbbs3FLEbnX91urt9f1b
# DATA t5tvf1f93w8C2JqUe/oQVvNDCH1W7TEJd97tacLRNBML3jPIwraAPo67oz3g6wg/BuIq5oYHB78a8vssC4D1UmESBF98MxJFChkL
# DATA N41xLtI+9zvdeRqIaQf67QbBtvtzJ74V2Z2HCFNkW+BnqcwfuRDEtAVhFjUulSWrak2fjyCqGWdt8kPyXciPu/3JKUQ952IYtprL
# DATA kO8paHZ6k1FTnAUWuVDryiBgpH0Wbhb6OyV1YbrJuo6bh1jimu01+V/gzydq4UDvVBND0Zo+O8DH+gmWlEP1iue5Leoipei+adbH
# DATA 8xlk+nLvC1rhzaUPdC3k/0mjdMRkqD0SLVyu0TZ9s2pILz2OzdZsZ81tQffUPQ10DcncnAHQx3dRtlG3fSoBv27fqtLnx7qvRh/r
# DATA iKpSTOWgNPUniqqzASfndkknHyUaIpyiwFQQLFW8Z9uTJNzCUrMrM0oKqd+BaCrWaltZVjjEddR7TTyyBiLkCnWqRt5Ufx6srrf9
# DATA fVJ6bVi/W797B+4NqrmsysJI7ABS42p9XzfJj8FMBDuCdMaciC70muYJDJcnxSpw32HA8+IwvL7VDWczvpaYv5VvYmCbGfcHfR7N
# DATA d5L7ZmkSJRSpzTJHFaX2YEwGz9UYTo8HVP8Jam6QA3cBdw6ctUCC4Qs53h+JEg0Hoz5Kmc6VzR6ckKy4lAOpqR6t5Zf1GAMr4lxt
# DATA QxQZ9Z565ZAkfqPnhawIepuB/y1INfotQvD7922cfLy0Gjz5KPvewNxz1ySHMvXKIoHZztatJmf4bIzs6DxXM0s7wVVt5E52+pz8
# DATA YRAl0ByeKBNHQOALuaGA49keRj9qI9HS3bIBaZr8dKDRWnc6dK7emkyq51qrW0PtEwTLQuQNmplvHp6t6r2DcToOTQCRzAQQdo8G
# DATA YBizZgIJXmRNnzI4w1hJnWylFuaFhqKWRe3BDvEYGoeJzwJcJnW0dOxVjnpmlBfBvoOWnYM2ZXap41xaHj05OsoHQk2+Vk/WyQvC
# DATA rVRj+i2dqw+oxpbWHNJPBAn7QxTuzBuq3mVsKOPGgazwFQH1HqT4y83b7bzAzY1fhMExUNCqcBBpCjLLVKOqOP3sfKCRj9VlDg3R
# DATA uEL3SBuoH3YTBAxN1L17OOmnXmwpuJsz4vEB96YdhlmHKqeMYBp9M1Fxvx8syFgyYFGMmsbw1hyhE6EPJpO4F9Q7GIOXay3Wj+we
# DATA zYW+u8APZ0VBpsASCAuAS+L2+VAJxV/4rNCZEOimqOb9WC1F6hTtTqmHTWtkOb+o91rQvXilm1gF30FB6T0A4xTrNDC8w0H1Z/+m
# DATA VWpZQ3Kc8+Ca+rTyxm1SHy4cioFFNFAiY0VaXTIGbJJ/6WI+XcyLMpwX2ZPJG8Z0GbUBsAaHYEtW9RxOwJsGauNB2rKtSOOKrk1G
# DATA z7Xhz5RljBhCJs8Z4hKd/zUYXT3xAWSGR+J7OSh0gR6f1cRbxQug/qyKSlWNS93gE7ATnMFFxpkAHU2ZN3rHqkM1QWRF13g7tcBX
# DATA gsZPTzrG20FKvqKYw5HA/i7cbQjb+v6Tvf3OxuOtzv7O9za3gbjuAmJ8D9YFLBJkHk5Mim6tIm45VT3a2P3BhxvbnSd7m7uQrBc1
# DATA eKwz7faV8KRqMC49IpGwEePj1T3e2Nv7dGf3gaxOfwJ9EpNjnAr4p2EZIKEZnoF9uYlFzbFg9YT+U97pmqa1C7bKI38FmQDwEDpU
# DATA EfEFvPrnGFBuFWBRxjVkUWKVPgF4GsueD9KhJ2nIywhsQyv/tFra9Zy+6GCFVvCh+rPlamD6nMrbGxWeF6hHjCi12wDG6ooJ+t4t
# DATA NjH2D1kvZhi1KGx1slTmLCwcWJFVsylsoySqd9o9A0NtXap2XetLZHL4odV3ajdsfSdTdwu4lvlWXwobcleXZDzxoK77JGT/EC/E
# DATA VCblLw2lqC8tupCpMqvMewUlwKkkKD+y9PeHR0cDhO6jG8E9bHSi5gx4iZJ4PW6M/vrMbM9T7goeC577VE++eqj/lHFWzehwL7Ig
# DATA GNUdhhuTqn3H6wk4cBS6kWN1uKlsl70D7gsUEA4x6GLWtmSZ07nbQ6171DYUJtE0relFIYOWYO2WLdOJSKn3MGn4h3qCG/UR5sj0
# DATA d+6FVuqBXemIBYVmcm6FjAuQDrv9M/VQ3WAx2HhxcF0vyHXKqbbQcCNQXOt2KSNOT4kn9OmSz0BRp9j2POfmqfvZRSq7iMob9Apk
# DATA skEZeFQVTWP497PzwnHBupbRsMezgerBs+O5sZtLjqju6yQ8N5JdtHwkdhnc+KL+7KyjhB4/uCN9oFZPPTcRomSYJzIYHh0X88HE
# DATA /pwpwgpjJqfO9L50LUZj/vxYHRLo2ge40xP1AbA5tC+cgcLa79Z92KCj4vFCcKHoDEsfoJhn7TCosNuoFOUF1w9oGvGXzUCFkCm8
# DATA 7vKihsQAbKCUyozJRPueNmNHyGIxXbfopeW01rrURpBJo5e6QncrT4IqEB7osFqKHFTDtMzdm/HWvpNsWN8ksK8o+Xc0UeyWdUyJ
# DATA AekhD3R0JAYAm3FvCMjzCM2fHCoBtT86oztgI9qQE6v/+lMcn2Z97dXci1+XMa/io3yfx0vabIiDH8L+ng3g/E3NOZ9P7HxEgR5g
# DATA qxsrSNrWPCEcE6Wyrd51XbU9M6WVx1zmlrNufdtXbEixFTNsJDuaXzuQabG9V8Ak9QD4jLej7JJl4Qh7FNw7wuBYGcosjpoq5IZ7
# DATA n2zcevvu3pNHe+jXQtn0OAyikR931cva1EMrPh686A+fwfFENU+CzGNKqVjV76fjlMxBKAGjPl7c3J6NJoe19AaT/ixzeShR5D5z
# DATA MZ6m67yFrreB1UnOKAuZ51RMu7U5ZeghFLBcx1+LpYyuO0OdNZm/7iViulGvlGPTC/UYrO8sejGfUpIfHdNJHw9VGoUluBIiQRhk
# DATA jfIQONSmPizAvUhxQXai3xS04l6lKrVEmoOqDeDVZRWuLhroAD3nOPS8ta5u6LFGUEoLoQKk75fWHdrKxOui7ijxZJVA/mIR57Ge
# DATA nKGZoDi6PfhA34RW+SZU9rWON4+GmsNOW0ctuXsHhEdvr60J+UGHjdvJbibr/+9P/pe3wQ+Q7pvGphi505nsSByhuzRSdlkA6yXv
# DATA IiLKFd2H/2hvZ/sBQqoXXlWI4FztxmGeGiKDeVxIqkT5EvQ25KXXEGYuQQCweSUNA1qvqqLF4VCq2aw4KHf9v4XYVT8bz7cf//nO
# DATA 7bu31tz4z/X19Tvr/xb/+fuN/9w5HSeTsRKm54ju1R8kzxbdWT9Be8W95IvBYIpRTnDAFA9BsAf0SzmzPlDP1YGE4tFIULzhcSY7
# DATA EcLJTwgwwsRlqqM4nugfwynnuXz9yNDj0eCF/bGYD0fm17xrYj1t0icTRzo4mQKpWFnZBxfDRGcWBT0x4SDibKUruzs7+1pTTwDA
# DATA ptwqQioa1JRs5cHmRxtPHu53dj7d3tzt8Jfpzcl0bj9KV55sb3k15kiU+vxvUQMNDYmWrdzf2d7f3XnYeby7A6iSbm2Lo9ObMqlk
# DATA o+/XCEs0m0CP97b2N69aS04C+/2HW5vb+1fuymhIIYGPNj7rQAWdDz/f39wDp0gbKGNewnMlQuMUdvY3P8P5TdODJ+PhvL3yQEhz
# DATA VumPW5+1WbimKwiG2xoP5qeT2RcgHzTYI6gPWS5mep5XKJdU60TJMkM0YHO5lQNO6dleAZ7ZUhdGyEa5svli0NsDt8OWOZN8HpOy
# DATA jXMTe6Vot4YnXiGXSuwmcKqWknlWDrYI27m98mkXeN2HZ5GOqbnQS7r50dZnMDsHdia2YSYw1rH9FPJDjyDhjH6kmOkhrOjTsRSK
# DATA CXuiT5NoSsAJylupXvqNx4+hJa+h+7iyeWo3CHfpKD04t19euH2h/ZDs338c7wjH43IxMlvYDlkj340wIxxGlTnwueQcEcskh7IH
# DATA h6ABNeMqet0p+LB2SOamhyUph6l1/K9MSKdvKbwDnegW42pqaGRjOO04JTGr3tBk9FtxQ0rgZj18MRogoNBagmkA8MUw7+CG6XXz
# DATA uft4gWl78Qbl39YkeOVGwsV6HPK79RjqUfM3Hsylq1HqmF9BKKS2MpOnUy0tGDNVJXXwh0CMISflEYPA6nHjb/a66J4MR+gZPJze
# DATA xaDGtJmSF4AFdR1OU6MF5eoD60QNbj81/TrT74eUg9gK+/p79ffdt9++/XZWNkdae47nBcRWYS+HmmaLEfqrpqnfN+u1UrNODqmS
# DATA 7XvTpI+FznXxi2Q4PEL1wPXR5Doegun8qYzgLPrunGbvIslhcyXnOGcXl6mhP5tMdUFnmY8U7SFXiCFsh3Nkq6rF8xVQ/aBjFojz
# DATA 8BvvnSCog2bweDLRor6S4iczcFtbXV9TVz8wnJ9x3+6tnJvpu1Dr2juZUi0DdRld1bF3P1yox1N131yhIs/vlhe6uNCdg9/Ut8jU
# DATA qqelE6few7TI+o4ocrtguPpt6YChNvV/QNL1saEkzTjLNZwK3ovCnAckLB0fzSnyiIK/8QOCQBzAA1waTRtdIqJratCqYtglpvUo
# DATA qjZP3YrEh/452SWYDa0V7Y7puGHK8ETVTdVpSKbuOKdrOkTrHKX9AfqhhDvsKSF/xzqOBJAIQgqqNZwyc7fWw1nt4X+P8L8pswnR
# DATA fhZ+UVKW87v11FX9dDjuT05rEIDMfxtfzQ3kBn0zatVL8gXvjSYQPoG+mmpU9wczJZgjQQIpHqL5E2ZWSW/WzY8HnCqe5uW1lx+L
# DATA RpeQMuK+xh642j4QBEZN2/YkmZyC1yTdZIbgFIBCEejTFZcmq7+Wq3LFeoaACAhAcQ3LJpV8152hj/AfP81v2POvfjw9B60YTkI+
# DATA 7ytuDVq1xiMl02893NreLEx9GpuaHCfbm/QUdwajdy6dM1Y6iR0Uc1kVcUxPps9mXTyyCeUN4olCCxd4MmiEDqIlaMWe53QwEp2r
# DATA rCFhd4s2fc3Fn4MUJgl5Qgribwar6CBRQXjdYfn6XnI06j7LtWB0TxE8yYKoXrXAA7jxLXzGQizD8qh/bxsL2VkWHmIiKBiKSWdv
# DATA yWKlsDXSdzE69iKNH5/oQslG1SxdrUWeI/hz/e0T6oMmNhIUmQVEdgUDYEHj6Ibu9GW+bVKO2R0cLSi4P+HyOjClX8e782TWRQ82
# DATA fY9unHwBd9cpmCZa2BT5qmFMsBJIW2kD9+JqDBzawzw86lusQ6jbwzqE1mjMJDibt8bpzHSQZsIpYcKobRkLDI2gPqMz5wROcopE
# DATA 4AyS5jvPkKaKcZZYW0JnQkVkzdkEk2kDvkcNMV46y7J0460GL0zvrtXP7TcXaZBIW2fGmImqHfFM3grf4prfStKb6gDBQREd5dyP
# DATA sovc99YV1AP15EbZEIHngBgueh0RxDEo2BYxongVSZwut0IMVz0HrzrUFTVOj4eKE6TqmRuDrh4UprmmyQg8KvVz2vfBaw698Yqg
# DATA 02XkayDEtUz901moMVxDjDB1wR+oX0vKY8zrHyZrk7Vbt8rm58kYnO2TJx99moh11PXK4B5qSCdQFYaGwbzLUDe6EHXD51/wtLHX
# DATA 2drb3fy4pr/SfcXRyIcFA/a/C8f4GuPkEDw7ELTQwsWfksj6k0CePs6goV/GGrR+y8szW1RHTQf/uX4HbiyT+ibvddUpEYcY5dm0
# DATA 9kFTkYbsg4O11e+2z9frb1/wga7zkLJSKg+Twt3C7A6L8QmrWchan8eINZMeOopebDBxIqqxfhm656X5AJ6pjiCBvAO3W0x1PraY
# DATA Oist/BpydVT4Cj0m7FLEYZ1stSKxuhUjqrbFgau4F5hjVElj4HQw7FzpSf0GRlA4iriPiLczeHO+oTWXqRxYtW0yGJOOCfndFfmY
# DATA UZbDXeBk8nzgMLCrchMGJG5aElGi89KCAHt/YAAzPMpC2zS4Z9A7+HVLu/ojk50WKrmmhqVaVxOqpbKyi6eJPgvZx3873NIMNM5B
# DATA zHqqC1hHr2kZH/ivjaH675CpvQ887RKsNj5Jy1it8GFQjA+hj5yY3qe+MeM+NfPUsyHwU8eA8BiXgu1ANWCY3dWjjdWPGs2b7bcy
# DATA bUKoWU6qeGvd/so+yHzW6q8K9nLpHIWTU8p6/Z2kqQM2drDe9lClgD6RYGE/utZi2gIXfKIgJ90pIWZRNbfaOra6Dj5k+IV3+quP
# DATA 5nAwmkDwwnyiOjKZH2PwA2ppZMCForkxmxHTWgswqe79JgwjQn4dxnGjdhBhbG0xMzr9pWR2YGxOLcZCOp8gLxyfpYYVqf9mAvMS
# DATA jXTy4C5lvjgM5kU8Cjdp9BLu7nFaDo7VoV/fGOM143bGYXZWXDik8QXSyTLpKqy+YKqWSh9uJD0aVOV13pwLdHwITklz5dI98uYY
# DATA 7Jtq5i4uS5TYqGCsmXA/r7MLKRxYdbtnSSbLxN09W7nkQtrNWCl9lt7unrgVmWWWwEaD7ngx7Uwx3y/heWp3VVe9od5pdwEnQxmF
# DATA sJK2qnuYT0YLNb0EC9FosK2PFEzzvIRpH2mGxD3Cr5owzfPjC4GzYhK+I7DKjRl4oucDyprGEkOekZaoXRK+hUh+LVtbY+Qxb55n
# DATA yIy6PZl/BP42EYf6ADSF4aCQ3z/c/l4N2jG8fgmBDqaAhSw1C6afFxIcBWUsE55qZwZPByjpZnYxZQ9Nr1jYAMNzcGKdrhtxQ0eK
# DATA 1cLWMLZEdomCTZxKzNx8f/+zLIs361fhyFAPtnbdOY1XQlHwXkW1QBpzaoLp0g+QSsHI1uVTFq5c55csu/S6IueVixNbYT6uMLXe
# DATA WUVoWzqrBDLgdcg5sMEBj/CBeLIcbIBT4exsP/zcT4Zjf29/CKlrHPpUcm58WNmyHDqzw5himQ8vfIOnFjkL/Gc8qWXl8nfhiouj
# DATA kER3ftXdEUGOq7YjPGInsKmN5F2jQHwHxZgD+6FoVrn5+3InGnBirwe8UHi16KNHsbotz49W37Vwo7y5esfDUX/Gm4b3XylnsSxZ
# DATA cpBQHOMucHyubsaiKOq9k+PxmVH76PGs+LeDmwS8A1PQA98I3koIaG4kAxhA48pWFETjzOq+mkh1MThzljWPrKsZjOao2LOGm/My
# DATA mET8Qs4ifcVX7aMJyMj6Yp4z8460ORuYoFr87Sy2LuGLB0qQ8XF9UUvBEFoFVgBCermMAcBwf2sCcLJouN1CC2gttuHAnTO+4fhM
# DATA OcQUnT9vEtrRQAcPrd+9/e4dC84AnwXivk/LoHPT7nCWY1bxPAZuLBD9GSKprhFxxhjCGG5LBkuiKirsRIGAQiZlHBdFB/vaV4K4
# DATA AoAlB34sALgyiKIDNx80ed1NDiHjRgeH3gGvmRb+6RxxCZY0x2SrCJhUZVeIUfjuauoRbwp0NiDRvwZ/zzqQ+MzuVzTOm+dlzZKg
# DATA P1LDUDuR/eTyZHUVv6a8owyccUrJGMCU52w/PNSiEw0rGQe70qKIZM4ke5t8RYiXjgmCNi2GlmOLu9g/VCLBz2CzpqmcQa2iwFp0
# DATA CtR2ZjCl5t3ecYdRQMWIUD0La36V+d2l6rj20hkO9w63i36VWdwEkx4Qllz7wGLKrdXv3rpI/W6Xbzsetv7GW/Q3sOCkXOlhlDJV
# DATA e5O8ClL1B7dKewJFIoiNg8IY56i61siP01CaMzo7h8RRDQ5VY1HtyXhoooWCEG+9VNwBHZ7Vb0odGKUqKIxAL9KViFKKZaGnJRUl
# DATA /RY+q0Hkg2JVuYyT050gnVT1DuoO1YDPY/V4TG4j6BL8PGjeQjStg9SL1Djs5sdPx+wolKwOFk/HiNXk0FLYiFQNqOgQ0RbkEwCM
# DATA HfSS1GxWUwbGRSVAM5BF8ojSWKITCyHacKtpmfoO3m5qpEVnQyBODFokIP6ClYf8ua1avSJaRoXgv7oQKDLy4Qt2q54uxr35goK2
# DATA e8fdWd5K7/3hj997v5alXm1gYpkP8in4QWKrqnqowysFrQwQ+ht9bZ2bKvhn1bAYg1bhUNhO4p967kb7rZST+UQvhwX/ww+cZfsO
# DATA o1v+O9RiEMIP/P4fnd9V64cOT2Ygc3UhSxcM6D1IMoJKDf3MVJzhc4ay5Ge5f9Ms3CbeVuGDbknc5XaaPkZKdpGgzzVDsdQFYpQD
# DATA yUJfXPUAjk2PvCE9FDibjVi/59zD6s/Vtxvr640178mthg7DvJBAZjwjIKSTVoIeHKy1oXrdZfFivc3g4opepFEidDoDsXiG6Jl+
# DATA TAi6022lyHVqmggvjk47OhwE0VxMUnIzPfTUwihxZ5owBG4vQ5KjG2f8Nz289xJZUt38bl2SStBE6ijaRB+hA1lt02/DdJc/18DB
# DATA elrh/PVMsmZ/Sqv0C2RESh+FMb+r8JvD/PXswr+roBIANkfzqMjQvLAoeuNiWQ2nqaHO1YKaeeDe8gjH/cGLpBXMMW2H4yG6MUKR
# DATA 9+SiNF0UR5xOLIZbj0ZGui/49C0w2jprKjalKYKbEz89cGr0ERKpfIu7GLcimIHra55TYxavcN0sebHUAKtNHLrcW9zjyR50JEl9
# DATA DoigbibOdg3LJT4KYD3Io1DXbgabMfyCA13HUswO+iHP3G5RP9RzDGA0+cL1QYRV0vsdFybQeuAB13cZKRqbMJXmN3dLmCuG8YW6
# DATA 79jKY7cAQ3ac0lGzTlAqvED44LhqwT5eUGiEkbpM4wAKi5xZ5AIwFYexl3H4XcijQHjNz6INAa4x34jMLcKP4IyEFpmwomBeotf7
# DATA K3elOwawKXUVH85tfJHuUMpGpsfog6Ezw8jM3tqRhK5mTvEAUFvekMh/BnFeNT9hL5P3rZOJo9qZZhR/4fmT6K+FDwusnq1wmclZ
# DATA 5HiBeU6cMTg6zOLIL2qKMmTpQhrI3vQSdfuRgqDSDRT0S7awXimLRUgeDtFBFI0hliIKmyUhmkkSbSVeCkCrU2xVHiFo957t0IRA
# DATA mdKVaJ21WKVp6fFH7lEgwbrb3fSR8UL4LItDhN2kE39JuvN7m7fCLSCX2KTOQz5BGoq8pwQTrZFaCXsZnzqXMmG8/z0wajPZAM+S
# DATA 8cTbXp4elszWueY6whNbR6SeTJ4D2oZRkRPEj3gAjp6+dkBGltfBe0hrCKYEmddyNcGC2WAPoK/AeLPM0VC5+N62r0aVNZwX+BiY
# DATA VMETNHBD72u8WMgNQ0UYBWMeqpuI3zudC1XdsOsOyTGjQ4oB2KY4M62IK6wuWk8GY8wblrFBAX+QctbtcUBzaF20SObNeG2ZO2eW
# DATA lQp8uMQmpw570bOLj9jWZsRasIHvbursmf2hQAFNQ4VjuEwc2O1tJhdjQGwnI2EOGb0t7lzi8D3OE4Npzvd7UzoVCJofeNQa6q+7
# DATA 1UrcaPZqLhoxyDVv8fwR2uWzofJZVgmKzVs6isOPrZ2msli+dM20YwL4eflL40JRRNaGv7vM4jgEK1wa3xnO1zS7GIa0QTu2/7W0
# DATA wI+wwGMnXaqQOUov4dWztLZwS7HbHu+suPdPuGf1gFvBJFTZkP661gKXOfaJinnMFTn2XXELey6GkT1Ms31z+VY2Jigar0b0y322
# DATA OOqOC1mi5pl1wQor8NMVHb7mJ+0TXCe4KXBDQZOOgdJYy+Hew0bJ2WQ6RDYHYCkN0D8iglgNf2pwwUZfJpwC/w7FeIJauS7pqhx3
# DATA 0J0NRt2zVce7dhW8axsAqJuSD1XDxZSUzrMJd8L4ei9zjQIfUu0JW+yZxUAaPqgG/1kbTm0GVIhvTRspSgPqBxpQpyQJDKeBK1dM
# DATA /Vnkw2VrwyuI7gf4mrHW6w66fkzhT9REUQmRnrVBEbjZsmnBVVCjZRv0ES/L+XB60YBA1JUwybVD0rF4Pbmz9t27cshGcDtKDQDO
# DATA 07EBvXk8yRn4Jgdli2ooWT0qB75x++XgTwQoH/6EKap210P70M6NQOJnJaHDtQ+aGD38Y8ZhyAJ4BxtypVb9IgkZgKrehh7fuXOb
# DATA Y44TNjwk12e91V5XVaGG69W2qopfdyg3GLYVbX7enQ27uBq1pXHPaptwV3leLhK3P2U86yjtzZnqYEok9pOgZKmlI1ErFXYfM8p2
# DATA 7F6CU6Sv07zd9Uv/Ju6QD4hmSxmmAWhTdr5eRwOrTlzuN2knLLI57pDCdIrSd+lxcnrYannL4aSYks26h9CfBMcoNYx62uH5ktwZ
# DATA O+JUFEY+5w3AOVBM8YAqwSMUSq4lPY0wWHAeO+nOgI+CRz/RD+T2yBfMHmvCzvK1VPmxmuQeoTgcDgzAcXqJ68WREhegSeKNZQZX
# DATA 6o/ahjqYdzwMyBcwON/XhsoRL0TgMOHGhbPKPYH3mcg0Cp8VXCddEQUQyBJfOCkyaB8PRlPH4O+4DFn7j+49ly9SdtTovWtpjOIC
# DATA Ph1/A8CAQAygcLDLrpdD66nOoHWDBhet4BLge05tWezg8FIVTHPFezB1tsIaR9sU3mAueFKRkLey8u89PEUppI4mPYPjwLiGR73x
# DATA fEQOEOplh112dfvwLA1d20xRk3sndN41ZdiD9/7u5sa+dtjdffDp7jJnXrCi3NVWFDdoxHO+te3/vj1vXTfoy7rgwpQBYraeOemv
# DATA ievUOMIVlP7J9Bzmq7P5mS1+Bo52cYgKQL0AO6UzbXEdX4fCV3SoSu56WumnUUv2FeJci8F+OBpLHxwRhp43saUhBMQZIuNdUepa
# DATA Kor1uDTC+QZ8KOUuddUw4UM0ZYriU7BaLWZ+a1EOQHuna61dxVtN+0qXuald2axXBnwn9WxC+WqsiyvBK//6ehlXwkto5Nmquj2R
# DATA jpmhFj4UM+7Z0JYvhorYht6oDkRSp15+eYdbv7/GWThpRefJ93W7l7Am5yAY2iS0OpghwE6lvrWzqK8Dfly36U+q24/9zdr3nSxk
# DATA ggPf86NcN2Ld52P8adnmKd9AJXukbCJL98JrTmLxRBZPZqQXRazf35UF8+2Gn+Y2vCmk1JWx2K5GnrknqF4qioId11LCOO7NR0iZ
# DATA h7kGp1tVAh0qF5ejHwvhTAAipulVDqrUe4HzeAN0m18MzvKa5JAxjlEYhBsZZlc1P15V9ypII+Q2bgPKwIdtma6u7nUomv3HZgeZ
# DATA naAabSWS1Ich/gsyqshcVQ3E7tY3+hr+amxu72xu79cT82t/89Hj/c/Ng83Ptvb2y9LkFJNKOgCeYZYWUJF7iig3vjUEXWcSAeg0
# DATA US4FZVBGwAHUUdiShdcNagjp6IkB2JPPDwIgK3p8Sfza3wPilWoSLgAByAZeSxw8olLTBBUPsDZQyvZeSWF7CQQRicy0yH4WUayV
# DATA Mp/a5KZe3lPjwP18OFnknUg8SfT2JWEnUNsbL2UmBzWNHGjj7BZEspCNF1mwhC2Mv3QMzc6rFQG0ZDHeAq7ovm4laKuO9cYzWrtT
# DATA pv29Yh9axy9IZySiFfBgVPso0W5a9I0zatDMBcKt55dmJMd4a+o1OgtkxYjK+umK1hDnaLqIoVC7c/OaiKrALtDWE+gc6kk0QAzo
# DATA fTuwx2A1LtpEMZZjhWMmEFkmGDB4TpHxWKuPfCajKC2oWdg/7SFLOXWssTXAOfLxIpyN72tf/Nri8E5OFT4uQ2Tuccd1OuiM0XFJ
# DATA QSCrnrNZuWnMndY/pZlIQDP3zDfdXqnX9lg0HbHS7OCm2YUXcbQ1lO6cQ+/OF9vBndPejiij/aPfkueToO3Cc+Y5TGTRpr1C7eDM
# DATA hkUKlss5F0jN+4uTKZtVM3+RSedrtLtXEcbCkuSL8zoyKYF0y4iJCMJGIMN5217Ib4Hyx9WLGDMLwv82MPQzhgPHp640r2Rlcbfc
# DATA lC/wUWQX/SuRnDS9YRiCWW7YQnRv3/6hhn+AxLR4gKW3kWULHiH2VXdcwacSxM5JX4eZ6q6Uww7fe/nQKMjCSeKGcjENGvcdj1+J
# DATA 24ghoxViKZOw/ioRRFSsgb/7KnvB03fAVNO6iLUwP1BLiQFvw7loxADstUu6vcqNlhZBQrk6Jc/BMLfd2tKPVzVZjeeIs1WhqF9W
# DATA myLkfkcgm1288HCMNpbgg7IGAn1h0bQ5gaY6vx2VjSW5w3R0OrKnZRY01BKh8ESpxvFyUxSq6cDOwXWhWZyRLd1lAdHLJBLpl9yJ
# DATA MnMv3btk4DZ+KcRLV44KEJ841Mhe2MIh+X3xjoFEQXFinb2emEztFD5coTGMcnMOJJ9TN4AoXEMsRE6pbh+c0AX6rlRPu0yDt1yL
# DATA 90Y0eRE9mt7eDed6UnArCYNFstd0SXTnjvHzMHTwqDCQAiUtbAnZ2Jqp0Boh4ltGt8M/YzrB8h3rUV6LwVR6CY4jYvt2R8hucTR8
# DATA AdFRqsertKgCNun5ZNjP0TZ2E+3lM8X5c0VuZ5Pc5nOY5Y1C1cW3oE7QzV5a2XHlvsF8CGurY7CtanF1LKweBhJUVISqL22RDGEX
# DATA t0JGdhIJD3GH3gMCIQH51MCR1GIbmBmg1oYd6eLWcAWR8fYKaQ4davQsEwrOg0H+Dc6Rq8kzn5lHQq/n9NjDjF5ysOLE81K6KZ+0
# DATA woz4dK4UssOoWHxGKPQsGMHlUDDW9pYSwGYVmqx9dq+colBWVm6FFrMEBSVGezEmtqdRcF3J6/FIuRJkymh56+7rFGtMJ1Orv6on
# DATA VqosuE2S0OV5u2cRvM/LXqKjexnFdG8HiwQRwVFzjxTqIsNzFW7oqjznzZ2iQsOJpSn+Nngjg10Otlk014XRUdGOFCt+swr2mAK6
# DATA RlfDN03QKmzwehJT9pZtXhSTi+6f3o6SmboC3maqqJCDm9Nu/17yP8NW+YZyPy/N/7y+duvu2tte/ue1W+/c+bf8z9/G//ykzPp3
# DATA Pr9cfuYeaB3yaLbm424OiZjNz/nJ6JJ5m+vJ48Vs8BgQfwrSOA96SnTIo6mbz8zjhRLC1UG8v7G/8XDn487jjf1PtFhhlfnWeJ6a
# DATA s9FRYkZ3NHlG3p7g1Kfr0MmGb3GmYZlw+NHG9tZHm3v7NiMxuBTjKzB2P9ygp3fpEUZf6hzFd++E+YwhKYyoHQ3kW9sfm2/Ue/eF
# DATA /vDunUjnTKkHm49xGt5d2dtXPepsbzxCl9uGScJERHjlj3ae7G5vPIwUWBUZDLkwiv6RqsiBdHfz/ubW431TwNZ02O19sZhyJTsP
# DATA H3T29p98CJbJ9L1r/QluMtxA778H/01G3fGz1vXB+Pr770HKAUQtygfz1nUEBVVPMRzvfY42ee8m/Xxvqp/AFcH6Ir93c/r+ezex
# DATA eogl2Xqwub2/9dHW5i4FKvUmJ9MhcBkEc9NIbgjkduedi6c/UFvjk83PImWPMAvA3TtUZn/ne5vbhaVu36JSm5/tb27vbe1s76EN
# DATA qQG9wtiiXp7jvz+kf/Lnz/Df+Ys5P0ZZLW284PKng0N1VIdHigGnF2r390ZddU/eU5NN10p7wzQK41wHs3VC4EgfNHIpYGQ5WCSr
# DATA 8Exv0gdPHj/cug8b8Y/2drY739v83DGOxKEhXVhI7jvMBGHQNqN2Q6FVIcTIw7N54LDD0JxRwFkv0K4CAmVHQFCyIFeTWHcsY8PI
# DATA HwzE091Bb4GBKbROEZ+bYB63tr+/8XDrAc6iuschZcVv9PQgifPwUz3UDpstOnOyvQDYBqOsql/r76JSI336FAPU8EVJx55s7218
# DATA tNnZ2Nvb3EcSnGYOmrsk9DJBH0j6cVB3uKASyu41je+qIUYMzDvgjLztQ6NBgH0MqnFj9QcardH82WngQf/u24jY2J3No0Bu8AIm
# DATA 4ZyCgxqN9IJiEmdzAa3XSKMfe92ofdBUrPbH09n4x93Fix+PF6MfK3pxsK669ePRdI5/ZKrQ00bjRvYB9wrzjW6FYvoR98IFv89M
# DATA wGS+ODoavlDb93QAKXL49m6JUHaFFY2g5Hb6E5RzL73vnGXlvfd+cuvt2xWOwIOdRxtb27FUZIaYYY2NGeRFn+L6qNWiwz7sj7vq
# DATA pz773bw3HKrfPFFFoJWXOaG6e/KMSlRIzn1Ow9VQOSUIo2pLSNZ0d/1Cv8FdolidtEwUB/nBZENZS7p1kpdGmmXZZSc+SqNBoRkg
# DATA cTt+cG8gxYPe5HDrMjU11E47nswq7GuCxbDb+v/vKR9gOtRduDtXZBNegEF1TuIvPBseqqnMUTkASukXd9bWlrBsnKC9zx893Nr+
# DATA nuvLG8/IUJ49YUljclE2tu8r8Xpn1220NsnJ5RUu2YgSSvaJ4iajnouluSbKckhUma1Pd7fQ56tgCHbeWmLehKdvji45rz+b2Jnt
# DATA nf2O+nDzvurH55fuCLohXD2ZReUeqvqePNzYxetOYT6KDllniKJg8Ae2HUsbI2mPVcMGh9scbY6XvSGPeDsLcm3bsxzXQHZOul8M
# DATA bBYQm7QEQQLfftvptv2z+FghRbOtBmQNG8WxiqbsgGNz6PaQxg2dKJxStBV1aFJswgP67fkdzgqdhnBihXXNHXboHaSOuV1tPPGc
# DATA t5q6qt50jvotajFQGtuBRNzfi3KPcCORBCTm+IQmtZJ+lOqRwfRG2ahleJ87KaVuXaXxfXZXyBPAG8DP5lJ8cIQPEuVib3mzoxnN
# DATA BBwY7bQQewlef7i1vaFIELyM2SA7IgsMNpeJfCxKdht0TyKY4yYslEpUzMqiYb8F8bKP3JhP+3xZvhWfrqF+5+HWo639MMMK97Yo
# DATA x0r3aD6YLR1dLBMLeu7bPg/Hk7o3BPn7BMJ7OmOCJa9hq+Yr84s+Mj/NNyXCFY7//icb2x9vPgiTuxTELTskpultYpMw3jHDa2Hg
# DATA mhEGmm5QrGsVFgbI+IYuP+4r5fSDiLPevOF9JHZLg3yjKMYerDc96F2dr8W2ARdArNzQnVgsdClViFJBbCkmupbGXGtFyxUlqaK0
# DATA IpcRpmiJbecuHQId0BxmMuQp8QbZX0nGK9Futjx6q4A+X86AuHR7hHY/eYTd+RZvIuyUzlnAN6NcnNcEtGxaJ1+Lqfem3TMoA9yK
# DATA QOaEyt+JfQ50+eUpw6rc64mycZ2Ptvb2trY/Dm/3TncZ6q2l++2rGi3mzNMZ5Xxw8X9mg6MhgIanulnQ+sHvgMVhQxLog741ehYu
# DATA 4KaBoMSv+AJBfvgp8L8lXE5rApw5eaD+lXkZVPFZd4TpqaENxIHnbpnsEYwgBSgyhBnfzefkf1rj7/lcpoPn3VGalWAR22oaAKRZ
# DATA x6ruT/A1oRNjfJ1XrOGmlVLc9g0MHfgbj4VH0YHu+217OXqnsxp8SLjH9Nkb6MusC64xULHRfUlFd1xdvXc2nndfRLXUig+raby8
# DATA wjrSx4hmDBVj3dOMMTacI1z1bErBi4UuMhpAxQWqSdLsY5YoPBWDOQtX18BKk/eOBydd7aKek/IXdxMUOtDv237EpvvWO1iVZkqL
# DATA UJPTnM0VB9yHdsFIoKhA5HaU+/AOdfuOrfKKXYoYjFT9eLdWzbhARGEfvclWT3iuh32MpAODHoUSmCgGRJiE4Guc/4BrhW0cQGVt
# DATA V+FsjX9SyarLYjHzy2pIY+1pda3XJhixvIxR/LRBamgDda6fw2Y/6b4YnixOipK8yIwuXjIXnnCuyZjtdIWgx6yZ6VxfA9egmjer
# DATA t++uZe0suwKxkTHrjF+Js0fLVIYcz6AGZhPA69t6n1KIvd6o1oJ+mR7iB05M/aiPKIWw3cJMMU6QFGE0RcOkyL7mQlXqEaqHjZ6S
# DATA v6ApiJIc60Z5fGL43JjdKOnTF2trqODW/eBdwj994p0tQSG6/ARpPMrzc9LvX1w43dGCPY5S2LzQgJ1Vlemp6o4iPPc3P9l5+GBz
# DATA twOAspuf7Xs9oZmDsJWaN6+uUjjFtCLUC23eoq0Ik3pn7U78VZR6nKfdw8libmzy+OumaOCiMcTkUQN0ieBtWknTubv5PzxRl8sH
# DATA SlL9eHPPio8O5lDOu9ODogAvNoAMR3MoyssmuNZJdGSf6PvI2DO74rbVSk6yJtg64SbdSCuNBsRttW4PH26BETE05BsK2iaCUGgo
# DATA 8mR9nYP1XJGwpqFqmqiR/14Jf8guJBfybhMk6Knz3LbqMPQqJGaE9svAFwImrKmPgJXWxRGpo9uKxvGkaurJnywmc/YCzgxpCA6N
# DATA DfAfCDzJErrEcM+SxGoqlZmUVbBXjDV1Odlw3fDZIKjnivjz4qSswvLvryDH7W5uA12QYlxs79DyoR+XmXc1F2qJ5lp/TY9B/mP7
# DATA NC+zlKm8bWKwOLgmTThcmSZivvre9s6n20RZtWTldl7st/xAV982W8+YTs/GPakIE7quVkTXVU1H8a2pvwPNBSqSYEgxhUNUv12m
# DATA tJERwySyB0qbS2izP92Vg3XCaDY/u//wG1dzs+oHwm8KlN2s/KVh44XEf3U0WuTHLlRW2XZxLRCebtlXRZm1C3TQvBxEC/qO2wfv
# DATA 9pqIKmC/j8E4V9yog64WLU6xARStA7BKnPExH6gd1VVLnrdqaR0IfDPNdL6tLLjBcj/UByfDHk+t7EzBLoDTN5l1Z2cJWT+lc6hw
# DATA f8RpXwXoYfAwbcB/7ihGcjx4wYYWWhdTW92fkYgquESLV/0oL1E58tppdiX6F6b9jkfnx75mMiEoRj7rdRw6oA5lPu8UkAZL2Rry
# DATA VUADmPhSmwXGVsYeMOXMTuAXUUOCM+FvzrRpgCJLTZqiYzx7cRWoOmlwjzTZpDlelUZBIWpBRnt4XJzR3thBZoOeukOKHAPzyRz1
# DATA cxRgCoC0nMKQG1K3QpGekN833RvVDILfp0hyuQBGL2Xehtdl3cAohyU59poKZMxZQaq/8MAU8j/67hvlgOrtbDhgppOjsX4meBtm
# DATA fBe//FxGPLJw6FxvM+oTCC9RYC4sJRVutDEww2nEBR0UWbjE7yehh3mz0OMsLtzt726GplH/TEEuARx2cpNGggsUHwLZq6gUWqzU
# DATA l6PJqQ4LzmNQHDIhwnz4fKDZgP7dmU9qjKcKcV1q79Wyogksdz/CxXwdr6wiC1Aca8UODFfUJG1JbVhx3Yw6K/5eH2X9PUtcuAvA
# DATA XB3/shjppYL9qsC4KACXvQCIVaJfzVKXxytuQksd32o5XSks3R8+G+RAqTkqppEfd2+9fbdWXP834VgRRdl5DWeL2P8u4YBRsLZv
# DATA 0Cnjmrs86AOhHwzHEzyCjk+E/EL9zJpLPWaruDgUn0ObGNjteelnxHDNx8v7eMgwAdK55ETddwEb8m7d1pQtdxDm9cEam5Uyjr/O
# DATA BNmj01hMwYethg0v/8jO7CrpjCt8RwovM0Hr3/DiV3PlKejot+7J8yZHH7AfRBa0nCccDu8BdbWiv2oykDeqJigUmy7h9MASskey
# DATA zSVOq9tYPMoy2T+jr0GkG1dhY7zYJYaq49seAy3xxHXHdCl998IYxMxVNCHcq+oV9430Btzd2DvT79oVraJfDMeklWWtFipmUa1l
# DATA bXbwWt1tQtvd1eyo9jE23ub08A5WBAIV+M1FhnhgO17FWuh/EgT9GG0jFuSJaOOsuY8ihiEqwMpdO/fBEIytzPkgYjMrbANXwxvv
# DATA J5ufhQPFcpUCQyhiYN+qPq0Wm+Wj4ThxOhwa2WIGtoi9Hqsr7TyWuJRRU/a8gtMiMJwBuPFOR5MzwFWLaSDtW3WXMdGzjgSMGZZm
# DATA GAwb2cCrz9d1AjRXkSR1oVRF4OO0ieTHiywJo1U81+ABJJjE+nDL0t+XtS7CUNMg4OXxYIZ4kexLUgAyHmc7Hz7Z+zz0GXFu9VK2
# DATA lWhIZUJ1REcXmyGpjRjPI5lbORb9JH/em82Dt/QYw6SVzOK6ftOrh2pnfPgQ0uGsV9HQBfBaztWiShIZNS/i9/aHwWKVI8FfZpGu
# DATA nqmmo/qC0O210eAIoiCHz47nLqPNz/IGUGJFa06cVFeKwS5epCGHxaNH4FrDQ9YCE8xB4/6Dhw85z8ciH3QQ7kCA+RwtxowCYrYU
# DATA V0EQl2qDdOe3HMQe1UnzVVEqT9shXbTRnT3DHoE2jvvW6yBqpfkFzh+dqXiw5PVCvW+7rQB6C0Tet5xKQv0ozD3eD+GPjtb16re0
# DATA JvAa/+pElKi6xZpTAQrGrNKHF5QBtO5U45bCN7rYLUySt1aYwp0x2ftifGrVaFGtoQ8LQGivyViw9/meSVeANM382nm8vbO/9+Tx
# DATA 44uSNaSDwYen1kN3V9D8KT5qnlgTCqafIAdJULDkc3U4YKYc7bV+b3eiZi6mvKcWFm9imuG4b8YmqFc29rd2tknXsicyc1c+ZJEz
# DATA svRwFZ6epScoOpqN/Z1HW/c72pis+G3nyfbG9ze2HoI7ufQJ+laOW9UjFxw7WnZSzOCfwdGTGwaKid+dAsOROYpelfKYsVMwn7Ow
# DATA Ure03Gv8yboP6WpDWsuOY7iqS4+RAXoqZNBoy0KhMnbMVkIWe7X9ROYtnjlpFPBOI9uTrmm36Ia/Th1tLvc+MSSDsFQQq0+Il67h
# DATA 07iwEKEQoAtRGEUyNdjKdC9vJim1lqfwtxFK4Trn0BvdXktUgr6U9BzEfr/ynA0LurT1HuH3FUO4P9y4/70njxGstSwknbI3BcJ6
# DATA XAUwAeBIsNQpcgeeZ+h8Jb4NLNFR1cCse6qv2QV3BOd2YHF6PLeRspt/mItB5Mq2WV1Mggbr/NQbKEnL2UDdWe8Y7ALNIv0DF1B9
# DATA lUg/JRqJN6BTsB00KoQ6o8h927oERjEKVAp8qbcdxRrCHVeEU1IOkeFea/kQO05XB/KiHqoj9ITglLWDXMu1qHaASy9XD3DBLKuu
# DATA IaATm0pJxu4sewqcSzKFMfjbUBYuOBzR0lkkdYnZsB4tgKgBebqR3HVPQ/KJYotV8vDELJO6mHy5StWwCcEfPBWejW2IaS4ovHIG
# DATA bjUD57ALLlJP5pMvBkqEnIz69WQ8OGVoxTqzKIncodchRtpWbJKFgq5TYLdo2hHzBIuwKMr9wXOYU/GN+7LSrZTmGPVhn+/tbz4S
# DATA MqDeHk4TarPUBHoZuADhFAm3Bi+anqvBaP+1NTeyp2glhRonvqVNwEq0pEuDjdbaENFmsq7paLOUntUD4UsSs2aEkmlK3MQtE35O
# DATA e7+ZvM5Rush83yHNn/Q+I2cZh4emp6enFMIGm1CRrfhOhQLqxeXimJkhevOL+0L9zUeI5SVO5wNig9ztkCpj1OdpU/LU4FT9DQfO
# DATA mUIos/cGZtCrVS8Kn+2UDjc8wD8uZAyW2U3Im7Ubr4d8eCO5tWwGzRfS2q799ZyVkzCE5NwZBXYimehoOB7mx0X0zNGD8g1CeMwO
# DATA DmHz+9IX7hyZ5elZUMRxDsQSMcogcoRVoShB01Hto0tRkW/T7ufRZE7CBnqlO4JqElVDJKSYk19SubqeGl//WK0DLUhreCre4AyV
# DATA NG5Ue1xFnWY9i0Q+043IZTQyepEXuW73X5CgM8+jKXWWbSWq5ofqhIzRV65wz0qVJBcPzX/6xZUtgFxBveA4vr7YTeTMpWNMtZhg
# DATA 1QV9MpK4JSdvTiavYLbDznpCKuJwhlYsKprFZXcx2LbGxpe7ICa5h5fomDRdUaCPI/v5Ej6sQruemB+0CBGRPzpbsHgVBHosVniJ
# DATA oEWufIvg4qbVaNyVB3hnqaRET031uHWdl7lx7O9ubO9t3N+30UoaojxmELeXGpRKC29P7tWBKyLVZxW+4W7MlcsIo5FPBduxIqLl
# DATA LEu53uDFVImyGCEp9kGQv91ZdAZkp4snnBtdyWuuS6eKemTZRaS3mKEOq/VaMhTbiZ5r7gRtOnyvzr/t8mfaMAmZqqC88SfB7Arx
# DATA 6Qyuobr75j5pz7tNyzPCzWLnHd/gzLR0B5aq/WleXVGX0n8KorNSJoiU6ZLk7nDEgEuoCLiuvpl7I9kYBWshcRJ64NnwGQaDuUfL
# DATA /XTFNYqH46JasvJNf8nbvj1jzwaOHKeXF2adEnHxRETtIOZGxCOVt6F4H6/QTys2uq3UE/8A+KJ0/JjAfcMbJX/g7erisdttGble
# DATA Y1dtoxEZF+XbiDAqeuqj7hWKo4Gpnto3dbob9xKdFBSoHp6HElpUjx4ZHDPOu9xuSyZeLFGJhucyQ4kMQJJA7GA1rsK2mfs739/c
# DATA /RxCyj96uHV/P83K6JYZ7vLjFQ4rXMlwccjWWUCyzGk3fcJcS/zxUmpZOuBvkzdygWuG4bhJnIu5WCX02QhvWp5KUEeBWVmi9Iiy
# DATA NsKWZvVnVij8SGMdzq/fku4BX9ekhdBfCr70nfMdhJVGmn3G9q7V7yTps8F4MMMtqT7U58TT+xhPxaYR2Izv4hJh5ELfktUleT7s
# DATA jijaWp9Wxw2HHxbHoRmXjHjU12XinI3O4TKhzrqDbyjWy1HT6BiLy4d3kfnDMAiGDACXq1jg1tFwhkEmY0iZxCVi+cHAzo9Fi7Mc
# DATA e4vif2nRFSXABlwbw6bLva8DBxkvdIuaqxq6FQsfeU0Y7BDA+H2yCTqRJdfI3VbnLskqDjTQ5jkLDtKTmN8gMIr1W4YsllQVCwmr
# DATA 1iPH0FzUMWfsqNTTvwJlnOltPQTay153BLFw4SpxAGU+hgDKNpg9j/nyunB+WmfgM1XXtrhSMBmspMzCCkWILjMDeLPIwW5jOgc6
# DATA NpJRwYDA8fMisI8YR8Qa8ubYgc9w+JnhXJJlcMZWxucQNygfq6OVzhTRnJxgfAjGnGtwAHFRkybIUlQPiB4HhSNXZWgTJMCLuMLr
# DATA Tli1mHlEXgDUNXPjjgYEGNSRyvoogAPa3DMgdXbNHIcdx+Bmz4ZV5URczPkyZktXVV3b8O9Ae61mJaa4dkLQabptnAvXBr99ycAU
# DATA KpMqJGGKnk8sJa/yrWLPqMA2RHiL0GMhyjk3kRVhr/ZbJVmkyP1fB0A9H7D6p4qxynRKf+dfVsQkR6l3BZJBCBsBxTB3r2g4lyQX
# DATA pnduwIxLE0Qh8bwtyYQows/aF36sh9xQV95A1TbRpdSOET4Qu2ZERhFXoRaLzdU7T9q6yP4lKYumCN6CcvjcaaAo9O2g7bq01at9
# DATA ZSL9SoSHuv+5eeOE/xV2oHSrxO758IxRnJzJuMpUl4BGEXL3ZNgjN+JhX304PBoOZmjKET8ZTUp3v7Z8k1jsTpBM4YmortUK+Xhm
# DATA FZn5YKT1+rWK/N6jN8T/ORVjg4ZY45ESvJlhmS3BMvEr/ca5ueseRaG1Lg2vJcEnHYwt3Y7A2LKx/V8MQILwcX0C+3+Ew5Z6Afgy
# DATA rO8mxEqiMCWI+9llUSnn3Zm682AAOPT7ZhLgZTAro4IGUr+wAxLeCD8xPfE9Xy0E15077gAYwsPi1p3z6G9IFCAGLFSEl9KKPxs0
# DATA Zs9Gk8NaeiPNsos6IP+1Rt2Tw34XizX9DHB1ncuFhhDT1foYKuMBK8ZCd54SdyknwrVptrGNdW1q2TYeGM0xj00NK+iRwSKgT0cd
# DATA t3xjXBS1zg5b0jfDIaWO24+ZoQLfnyrKu6jvj2OoMHqcaxEfkarB51IbfllHx45jwRSPgiyQUr5iuthPhRwZ5T5IAlO+CUXFsYjn
# DATA XZF4VrT5HOkrMiYrd+mZkmKXxlLENN7hZY0K1o1qsWNbK7yfRaHZw6+L/RAixSvfrD7e3N7c3RAG5W/0cnXV+4e184seUanMi6zg
# DATA oiJuRDaqIaYrelDoyjBM51LxFWnVqw/4HhXeNDPnUllWLu4hVQbpYzwJOo83tx+46LrW3lEgJV9GtROaNiIbFsdX0WuCa6o0Tru/
# DATA I6SQDdYkCBXb5GOuijQvnueIM15TWJsMgW/rZ+BPSy3qgb2WNZzpUb/jrUvUl58vztT4cj8dG7Ekm/AXyX0tV0uP2b8+eD122lsq
# DATA b9p4raosjDeNtUTWvT4Y733n0JfzNfr+NdUGrsrAm0bn6uFNWoHjMtbpcDk7ZKlUQOjpgLWhhlCJsM/d/KNKXpyhq9Qz/LuxMXu2
# DATA gMl+jG9qAla6lW4RA08OF+O+YuOJIn/dUQJEVrOLHAnjZDFPcN5A8wUZGKDPecMkQoaaAdG80+XGaunqqkRmA81l67FRJBR9QdJm
# DATA aRmBxKImoatmxqhZS7+j2Vudkdtntf6wBATspUcTRsLEXG2c8tZgjq7wGW+byh3U5HlVbCLNhxGCjb/Df+DLHDdMFk0vDq8b0PHg
# DATA /NMBDpUC6GyBn3HHA7cdfOlk37QOAepNjL34ZbQYqn+zkrzUMsfDpnhaO69qLH+yUJ3JE7E7kShGp7Ju9r7ZCtALb58G8+SInO4E
# DATA 1J3ZqhdOAr+JKlNDO//yebZzVm2+/Mnh77t2CvvJYqzuZjCTsGWg6kWuqGrBnDg2k+icaOMJ/rDGC7kFymZlOhuqIyGgmanpKtjM
# DATA WcA61pYZuiLIIUEHzlMswUwF/4ZLf9gfJRfDPbcFSAT5XF3nZ0GH1hXJN8fVpLcBZZxN6SISBJiT2l6J21mdKiBtAFxcEZ+o00FV
# DATA V6cDq9HpsJ8CdE3Jt/Ma8hw1YX/w+/sfcCfcR1pL2Zievek21tT/7t65g/+q/zn/3lpfv33n9jv6GT1fX3/nnbf/IFn7NiZgASgV
# DATA qvk/+O/zf37GuPPrpOa63lyvX0eR5Xrz4Pz6sH+9eR0FxLmiM+rIXa9fx9wa6vHLv331k1d/8fKXr/7s5S9e/urVn7366aufvPwy
# DATA efnL5OXv1F+/ffWn6pl68vJr+OvlVy9/qz4WghNU8X+q1//y8h9V4Z8UfFVP1L9/oVr4zau/VkVe/hpeqUZVUVXlr6A19X+/Uk9/
# DATA /epnqhs/Vf/+jfqQalTFf/vqr9TLn7/8ZUM1j6qw683z6zrzi+rEe9f6EwScwFQd7z99On4P/khGSlJrPX16fTBW/3n/veNBt//+
# DATA eyeDeRfzKuWDObxELRy+xzdw+OHx8+HgFACY1J9aEwePT4f9+XGrr6TT3mAVf9S1zWE1V0LjoLVu6zqez6erwCeew6f3qZbVPci2
# DATA NpyfrT6ejIa9M68BFuZW81kveZrmg9HR0/ReQlPuP5yfjQbes+HJM+cJOuU17yWT/4+9d11y5LjORV+lHLLEbhHAAIV798xwD28S
# DATA t0mK5lBiOET+KACFRmkAFFgFdA80nghKsq2zQ46jHT4RR3EccbZj/zj/KVnc5qYkKsJ+ge5X8JOc9a2VmZVVuDS6p7vnlhLJBgpV
# DATA WXlZmevLlZnf1/sJNb/6aUrODzf3gjQsU16sS6B/KQtcy66u1o5lBIX83/OOo3TB6Hke9uL4gcciO4SWj0aY24zIIY3i8SBllzof
# DATA EcIOyL166QQAXCYl0Mn2EFen6+TeJl4YpFgImcdwrhXv/nwxWPKzcTKIpiB4Upy1BAwBzSegnuRcs6nf/QAxc8CkIfapeH/r/fUi
# DATA CufecTwmCHn7ltx0m3cGJeEYxYj6UjLK7hDfbwUp2Ut6C9cr6fERfmNsinsnlPwtuvjqw8mY32qnxK2UjsJwvi49NEGln6YXfIxX
# DATA FPVj0hQg61+55Se4AxOEMLl7+5bcSB+4J6CbQKSQTYSDSXjcHio4deosY0qS8/Qgmtm5+RbcIG66Tz+gdZQd3L4VSG/DW63ne5ig
# DATA 5IqTLSIimXyrUBrT4JiwThSUx0FPquU94C+6HB0Fyvjwhg3p/eA4TNCPOS3rrpTsJwpTc9/9WYAO7KnrxdthgubeD2GPJ3HygNuG
# DATA b71F+VGVigILxBzgUV0/t5WgVFYVM6wq4QkZmWp3PxoF1IQzYGtzdI5MnD4T5ptWKPna3dszui308Cx1j6U3Co7pQ3yMKDH0Ckfc
# DATA ASBAyT+jNRiuwlLjikfP0vSbN94RoqfeNkcXW8YLNB0e1gEv3XXprbO7twfRcZZvGRrSomX0FvN5ocPkm+J1Aqv6Nb2Q5s9g9lUV
# DATA XUgFC5HxdEC9OpfeLo12i/IKO5faXlPt6oJUun/3B4k3iyhjixlVEg0twwVVShyPUd0+qvuNYNxf8MLncBzzLCIMZCe5x6O9N0iC
# DATA E4w42EGIGqb2MsbhDeJQmnIQzsGLSDMRwsAL9C3KOFaYmSKHKZP6MUH9CMF0qfWL2J8p7y0Y3N3bQ5oSwBJn+R5F1mVXBaLHMttA
# DATA upniFaVHN97VbZ/LSiafhmfu8cj+nWAyOwTuPw76S2TI+/d/8y6Uf2k1netbGJTQn5QvJ6efvdZ5e+ftz/P2YpaXcPJX7OMv5+LP
# DATA 9/DPkYO/Yv++k3u/mHe/EecuFmkX3zj0Z6cH8YB/vu+kkT5OQ+1B72m3KWFBeiN7d+0/7SID1wRZMeOhOmpJZSez4vCMaiJVBf0o
# DATA YefLgcBCRXD1MKTRLjjlsNw4DBIWDZiQ0ybLGpfYAVMhokk48HqLaDxHCTA+plJkyukPUzzCaEvnT5cAb8g8el/jgbQICAQOxNPx
# DATA suK9M9cYrg91cnh8VBy5LY5YZ8vjGgoEA3gYDlNyFtEoZYYF6OtpyoxJ3v0wfOB9RraCbWF6kWIUjmcc80ImvWA4RCsBkATDcL40
# DATA JfybeJFkPloVjZBO6iWLqYGaPWyrCpOK95aSNEKVohyLGdAKcKa2Qth4yhiGboBYQwyQRMNDinuC8XIe9RndUNnCZI69AkdUhAD7
# DATA OPQmOqTVH4X9Bxw65SUiDp/mMvOfn/8/qSorosW8vyjtxzNKh/Gk1WYV7w20v8fr+8ytQQVbouQqLTyBrB7jFeGEWmqoE+XILfX1
# DATA IKKxaByWGAdCLwVAWep2muWc+sScG5ueoTtMjXh8BEEZ1uzum/HJVGAeKlL2sPXJYrA3rpA1sVO5JQUIp6xSL8cI1w/F0EdxKk2L
# DATA 3YsJQ/wHYTjLOnXQ7wP7j2N0hn6frx8hoQhcjKB44sok74F00or3fsz3LbjV6PYw4SZDXZoehURnyPAo1IMEmc97GG2iuRSBkra7
# DATA C9XYgoybzVz1Vt0rw4cEFlHEE0rMVMWQJy+5hnyHcmw2QKWgEcG+v4EMMB4OslALJZE+wToIkMWK9zoGH9nDgCZJ4BdDGluUudJ7
# DATA cFKMfxOTUmj/0tOc3ZzNTjOcHWHyjYH9y2D9K4D6edBEeP+7j3rxQ4IvP4VQTo+ttExXHuOhR4R44vG43AtpLhzFyUE6oaRHj5Hu
# DATA o0mQkDUcVA+xUnKUIPRzcBwke+XyLJiFyf5hPx7TI3KJcNn+Icavg1p79vBWrdJqevIL0to/xH52GvJPyidJMDvokQU+KFPZBo+D
# DATA R5JMNKUOEs0PoSJQXmCTKmG9sBwPh1Sgg4rvh5PHwcEI6TziewZQHeFOUibj7z+YUt898GcPH4uRlKLpbDEvyT6wEp6Ar3nEWVTv
# DATA 0ndW5O+jQZSSG17Sz/zq4Th8eEje4mha5q2DB/0Q4taHP6HeGQ2XZdW/9GWanxJogV89aDRmDw9nAg4OqCZozPRqlRr+HkoLHNRm
# DATA D72UpjQDz6q/lYrG4DGd52uayqsvq9ZMgkG0SNXP8qVEOZD2KJ9InlrN6iFNpVJKZxazSvdhoRoPMIFRdVIxXUzXTnblkZVNGqam
# DATA qey8WjEHldSPGaFi13gaDu5g8frTRysF5eLbCYiJqSQOqGXgVQaP4lnQp9ngQaXZ1KVRc0AyjiEBhLRMeDCCB1KP5i+yURSuiYkU
# DATA LmqDKd67mFC3WOavPqKuDYs5qBcale8i25eftS1T0zyWfNB4vfdjniKxG6de+em+dRFNGX+6v2LDPJM+qFWr384ZXYuMboN14fX7
# DATA u/fjzHRhuZW2Zbja2Oq6EIX8l6yLkn+VXZ+65qHKKn8WIy6vDiLU7crpKKEvB9XHueQIq3/6SGeu+thUiFULtU6V0iZji34aHjBy
# DATA Ijf1mOdHpn8fJdHg8IiGoUqdS5brJtWq3F3hIplnNg0GnEwbqRT7v51qg1IdQt+B2v/R1jbSpatV/KZOVSqQ8hUekRd/ZCfcrlbN
# DATA I1Wv0qBHHo9qpZFfGtVLMzWEl+fxjB4f1WT0k9dhfgWYLAmVoA8NfzeZ7fmVBl5dalWaxyelZgVf9mlErzZUTlWd7B+OCQmRSSDs
# DATA igzIrzQksIZHqVyp1pv06OEkeKjKUGv1R4cqU72Y+ueEClrnTPu7Za4mw2mpTlnzueKRtVrnnKxRXvwmqjP/bn5zXd5ML/FUrVOK
# DATA 9WKC+Se5ZzxGBeuitdr90eNoclRKj4+M1bDm2qHVX5WBBIt5/FjmxCXeryAeXXUVCNPV/CoZcgkTpj086ZW9FsZ0kxFxUnZK59pq
# DATA 0XFxuJx8//wkDKdsybVKs2DKtWrTDCum2tZZ7uMKRy+kLttSlw2pS3+1LnWt+VUyiLV+iOYS+QLxuMDoAf+Rjucr18p/H3M45Nxa
# DATA KPbTTW/3AvFcKqp/BxD40yL0ODBI5bDQLR9XEA16BJoGvnEYPQwHhz8tcwyGyn2ITlmuoZUPoe1BNY2K3jBEm2EB5eSUxQU9Qip4
# DATA 8nGFIE2sB8eyqBO20Hb5UY/+Y/a+YexdTKbpQW2YePTvpvGNOyin71UIOdBruKw8xGpYkzVpo0kdQe4eRkeLJDRAMrvaDzgaaqVT
# DATA 6fhJ1j9RqkqHX6umEufbQqfwfE36aEUB/kLVNKuZWfPd621aPcwDUj4LO3cmu1Jp+F4Z/pp2LvlFHg2G+buo6tByj3ZoyySc0axw
# DATA r14iO6dG2auWqGVp2Mhy9LjSD5LBI8uzWF6nxa6+aIXpIhnisPg5+GI7HJX3erMDzP7L/VE0HqwWk2+pIHxeqkwWNCl9ZAMEvkIJ
# DATA 4XfbeLpShyfY3m+jge7aPrUePjdpkG3Qv3X6twVoVWgnts9cA3DMLt9dNgB142CQSGE0lDIfTOcjqZM9f7rv6bJsagl/FbU9rpi4
# DATA adHWaRigYmGQMLd4Cg1IBRrHD9cKr48PSBGxSsvJtTvo23zVs51fu4rrVJ5ovouNUmWqEUcPL7lewvI5jyuILRi051+nXeJNvJiz
# DATA ChG1b6kIfLtAD/TX9kBOSzYVPsoNVgL37HHeUza3xQZUydh/NNbNKK2+UJfh6GTExzIxWh3QpIxHUZ2jAyrKfGnKyJ6wItvfcxi7
# DATA 0tSoWXU/X4YVHYtcg7Qbdumqh7irzAs46i1ZHHMcPdoBbhTmKDRy0Lwp6oeP7Copzsd0d9TdQ/xuRRqFppdHFogyWa/u4CbkWS/A
# DATA dIPmgzsYSc42PPPNxzdgutUOYfuU/HjtVXcDaPlcejPLMaufUnLu06NHhbgBdZDgqBgdEWi7xTZNA/kyiUzyNtNprU4qN3TNXlDA
# DATA tronrfjWAi4oDuECCFSSnkwK8chBzZpn1Ro8UkpXyCq6GLwZBOkozFfwj0fRYBBOP811oL8QIcJgOn9M3e2RiYM9ZOhuz40wP8je
# DATA 1zin69tV2dnUsQtht2C6PEEY+jHWRqSVh8EkGi8P3iCIFZNfLn3yyrtRT++hfy+exp+8UprQH0433+epLgfkh6NxalWTv7s9qljK
# DATA o0JUqhi0KuB1/U4vN7vlLqwmUed118O8d+Qc+2rik6VYt939OtC5AwAsmnwny6XV+ywbaMK/qhtyYQ2eqewWn6QRO4tWF2aiG8yh
# DATA MovG43ISn5yPshWmnocz0+p6GG1kP2EQN/2/oQboOUJ4nF6xFzzmn3TD0RA5DmYpoRL1wZ5A2xbIjnk+Ks0HMi3jujhAbnJ+dCdj
# DATA nG/DWo8rlIPwEY/kMoAf1G6Va+wbrRiRBRoEM8SL+Wwx55MNxcqSORXv9i9j2WYNmsUxt2AeJ4+0212HZcWi9UBnDPrxf5mEgyjY
# DATA syBai4a1/Ucbgw52pKHewtirogr53qIwyap3YmOR0xiY7ko12TbD89ON889Cp6xj5mpXZX4+aYIuTR6reW50ITCmwerm/NgvXz+F
# DATA rGOxIT9D3LFaVgDD5mm5P9QxxqaFUvSDd+25lG2efgE+axi7aheNOtsF12FJo9yN+eGwjIRe2Kt3s8bJTSh8CdOpqWbePexe+p2L
# DATA y4PImvkPD+RkSqbcM17STMtJOFj0w0F5EnOzyFfqHevWxDjx75a+eyCbPuhDMES/CabRJAsZZX7+kBdFojW/6GzIKR/dF6UblvRi
# DATA VDHgIfiYW1PBDyvkKyt11qjAKEDNDXs0P31gZhvFmx4/zq0Y6l1b2CFIf7yHk/GU1z6xL+/g1q2Tk5PKSb0SJ0e3/Gq1ektt8MIG
# DATA otfjh7ix6lW9VoP+4WVfWLwnGwDpO1/0ZCDLvif8XM3H5yG5IN4zVa/WB40uNj7evc20J7xb6L1ay6t1R3X/uPN9v3Fcq47ov53v
# DATA 11o/zT089If1YV0eRhbzq6IpecjwyQvZoYk8Tea5BPFY7W/jG7PNWGS4vSV+4X1z2e46tfnJXLUXnQ+yHT1mD0A44LXwpdmAZ1VJ
# DATA t+o1Gk2v3m14frM6rld9r9apl+vVtldr1PMVM2gNemF1tVbbda/eqf+o1m6Nfb9W7jY9v0aPVzvH9PddJN2s+vmkwuGwxnXM04UH
# DATA XP5vNZrNajPMLpZN09dXXopUO7Xjhl+bVMt+rYFXlrtdzozKiFcTq7jkG3y/6vmN2nHNr49rtZrX7PzI73Z++l6j3vXqNTIfvzOu
# DATA VdvlRvtHfquTL16n3w2DYCXJdpNqpTuq+dVJuVWlf47xsUGX643OqFajy80m/XNMHws577V61cZwXc4bGy1VbV8kQz3ACcVHKhJ8
# DATA oCz8kOf3B6qzHOqp7cG3Ws1Wr44LJvpEj/D/Dg2gWb3iH3wrrIXNsH2oYmwH32p2W+1281AQxsG3esN+p48nOOxMPw9adX9wKMv7
# DATA B5+8cj88ikPvh+/QdOGjYETYs3SPt4+lNBSW0zCJ8Kwe0na6HcNTBbstCTJlQ/qBoEnPzwedOwIEzO3GG6n5zfdC6tNRUJKkC0tz
# DATA h8VAGMBZqV1pHJ+U2hII44TVTrldpvdb41s0U82nWAyU2zBPNczqAzqGnvcTubtmOVQpkJNvgP/pR9hJ9OgCywPZWoBEAAuwSIJW
# DATA 1YuBGw8h2uJGjHxUoLoRzOZKW1op2nngTkX2VmyMYcN1IpXHq339J+jqn7yC3Xs0SET9Oe8kn/IGSO8vQVzm3blrtkBWPluEyfI+
# DATA 7wuIk71037rX3HwvSYJlZZjEk731z90bj+lR61m1l++vwiVIHvUz6OEVbAek3PLc0nvV++SVAzuDk3CCU94icPZeMNvjRI0qORMn
# DATA PwiXJW8YjMcw7n3vEYgD6L+SgBDy856y+5IJaF+/Q1W9Z2XqVXCd7R8a/WLWcaGXLsZj7zVvT3JRGQUpXrZPl9QVSkquHFgZOPBw
# DATA 9FM4DZjW/9B7jCPP/RHlSr3hIini8cd2qflwvhRbidI+0o+n8rj+4VDVRa786YbylyTfsJLpUTRcaoEsUy3YYrOmLEMcEl/NZLDc
# DATA w+R53zRFCCrcv9z75JVvSeT3k1coaZAWhWOIwVZwtzqdQTfi22EhyVF8sjFNAaMXTnO6mOxFg/2sNO8vJr0w2eM0PwG9IP1a0bWZ
# DATA e3SgNpHuCS0cEhdeDHrTJ6/g6y3qztH0UB9zkTMur2S5XyTI/g8/fLciOy5/wMdD6DtY4LzXwcX3Y6Tzacl7hIQfozHk0cDuSPL0
# DATA W+OQeTc+eSXgaggq2P0H7ptkjG86v+hNlGNc6o+j/gPqU9h6+lE0CePFfG9vH30cmUrCYwIVWaYoHSjME35VVSFZwfqGbgXMJvBy
# DATA u57iKTY07w2nKDjaBg8wod4EhCFvHVOm31WcLZRGuuhNImrIkhcec7Pdpcf4YwXsM/T3TdmYtaeamhOi6ThNhX4EnZBovtzbp/Sn
# DATA uOGxyupfIns/lgMXwXH4KWWyQg++FfRHe2rzJ79oTKA5DYTUjkcXyhC+Ij8//lS98S9kBIxS/rvHN9Ab9XM//lS3EtU/dseDAXRf
# DATA 0pfrS+bM5Psr5FXGi0GYqmxkAyL9Su8zm+Tm9zSJPlrY2vqGrN3nTru3BC+oeSZv/Hjna2SY96U4NMDIZ5w3enyos7qXPb6mbdhe
# DATA 8D5dnKuoKv15h+qgAshdBKppart3jFxApfiOt/b2A+/HlQp/HpTW3WEaihBwimJyPnh4tQojmc5VEUa37BlTrWYf+mI20JvJcxv4
# DATA Vb2/rra9r9/jfijPSFq8pT1V29lxJpQAxXFY4R7+WP7Nm7dZ8MrbePwwM3C+JdXNRj+ZSjEPb25CeZja0KSCRkQiKxjgk1fW7eSz
# DATA s8W/S8b4o2SAm0GSz+xBftcjsXxbZ6J88sa2UQVBMjZeC79sy/aByssnoAKdEPYQazNZ2GQ5G+pTZ0BZj/5K+G56RJNBQB+PYbxn
# DATA 3ksXC1ame8sGuzo0ByrWWxbMJrMbZTu6fgBXjYfmb2oklxvI69PcisEY36K/F4d76ZrvCCeqqX6uZGZC5pRfk1r0/vZvKdcwCBq/
# DATA Jnv0J343PgmTN6jy9kwVU0dImcRNvzL3NKEkFJztGicm6L7qoWd1CFRq3ujogm0aTN4IEiC6bg+a+dxklshl2fe+8x1vT2ftzh2d
# DATA E2SKEzImYOrtzh1VFNgvbpFlPXrzX3AWpLvxx30py6uvSkMpsIOVQ139/CWDO/i2L3dkyUp9YHSsZh5JMR5JG+IGk4j8tq/uKbgP
# DATA SYutlHMYpuw4qOV1i67pjNyP0Bcto0BxTDtu7cC5h+hFyKMyU6pknch+3uJwo0Ice/t37jJm/OSVt82hMHSTV/cA+z55Rboelf+7
# DATA 8p3ngNzd5/Hb2Fa35++/igL/++8qn9D/pm/qWXIczznU6gVzr0YzllclAT5sRgnQQ+vfQ+DpVv7W7F01ftd//MZ6UGdoh+f6E+nc
# DATA MgPMDmS6g9nuYPZ5B7PdgewX+kC2l9turM5BP9MHtU3kjH/OnQAcW8e378+YdQ+eLRpA1kSf3s5u523FfE7u2TrP/bycajyPuMUO
# DATA lHL+JeJ89zaNtMVuqBfJkA2zUtGR9S5rBU8uBGP+lj+oXly8ki7dj1G58qbltK+zoeLYd3+wsvbFMJXwQOHgv/UMf+FycAXM7nLT
# DATA HlC7gw+G2gt4KJkvsanYPD8T3oB0FPCJWG1RntpwQdNCPo686JFf8xDV9TAHoTQ/43zwLqUoTireD2bhlM/5DvnsPj2kDvOzsXqU
# DATA 1ghWRzbpyTYEFnzC3fRmaDVQQlPFG7Aj845XiHFrHgE+T8zZJrRAIPsI59IMDc9f4ZgzDA6nu1kZwvtgYcK93hSXmf1I3hHRT4sZ
# DATA YENa8YCl+MeUIVU8RJCHeswASE11G4LLMVMADBcJoYjFKhvCi3nY1qTg0JtDb+eht7yFOX4dx69zUdi2ESBeF+/OfWxhs+gg8BrE
# DATA NkGcZxh4nh7H2zZ3id19nk1Xl0NyvP7B+AOLImpLjr7GjY1BSHAsxwR0Jaso4N5k/7bERHUHnPJ6FBpJUjPPmeEqu8JRMd7+UWny
# DATA JiLNhU3F5w1RuDgJeL9RU20mCWe8+6giI/stzmMhqxKFMOaAbztkVD9l8mkumGzWK60rzKZERuhnHaXhC7cl0Koype8xmTIP3Y55
# DATA wM8y5+PNd2sHfvX2rVihwuI9TXVPc8s9taq6iT5kd92SbGVFUVhd16ZaBaMHs24wtymPCDbwEwwkkgm9l/cEq3Kq1VB4L22a2SUZ
# DATA eaJjftGM/PRcauCWJIH5k6otWae1U8ku6R1q5spdC3AGmJBZA4BNTcWgUbr9gkoF4hcDKN8jZ0jjs4BGHbW2+j98bDjlns9A0Tja
# DATA KBEcWfHuDQYen4lVsCDV7jPDkN67WENRrJ6YCBhPuwD9ugR6GZQKEKcRB2/ELgx622wxHvOPCyzDklOPEg3+f5iGwrwjJDbC+xP1
# DATA IqpioarXJFLa5rFgm3IWCJYAWDCUxkiEeU2UYlpIRZrK4KdZrhivj0Ggb41y8IG9kPkyudJ4gJcm4dZ48VGz7QAdcHbA+TzgXABI
# DATA Djk75LwdDj8DjJUf0du4c6TCmRcMVG/IYHOBsxHOxfC8MSPig3BODTo9Emq7PPWiaIvFQ/itWFFAZkyJwodYBMmF+Cy2K0orqC2L
# DATA t0d15p/TRM66s1OO6xIyMySVQDDYpwS+xUCyy2TY8XCI7V+g6eOxIPVG8Qn97FELibvkuq54ClyA0pJydwy/i3EmHvLAwHVu0VdK
# DATA zIqLk3d684CjmfcSuKux8XSmRHbR3uWgXNAnjAMizRMasbKSwfOWecogG6JZMjUYp7xdDEgHRTwiLJbqUW1AjTei0YxbiYspp3wo
# DATA hSmTiiOMSNDpSOZOAmJ0vCyeEGqcK3bBAKjggaeZQraU881gySPx9oKiDSVUiTbWZbyv4o/DMKRiDaIhU/vR7A5ADQSH2MOIfQhk
# DATA VnPZgsE6yvQLuiJ+YQjofcRyPh7rFCJBRlasTYvAIJmiLohBdL3FUox6OYc9Y5PolkJ+GKZrCiiwImfCq4SqxtQJpXLc8gSs8DCy
# DATA Mboge50kXAdi0aQljSOhFBcMIpy9E0cnOFWRSZL1fgj+lwFVIuFCxn4oPnDegsAEP/FAIq46pMxiZ7DuibxT8KSeSmuq02GUTHhx
# DATA ZN3clgv1EdWNzMeh9TvDMVKCSYZtnXqQQc/Z4ncq8Wu5n+qDzZGggJqeB6lgYR6dvPc0uSeNriz2wFBaSX6bGDJ1ngcMjzE1IOBL
# DATA LR0s5hGGjSBhnq6JYp5k9lMZUKAvJWFjQgi4rqYUG0v7V9P4ROwTvYS6CMZIELbqAr8Zc/pz7KtEbUtfpALNEErgoZF9m+ASK66A
# DATA zk+tjC0N0diIdCU8XUiouan6CCNRhUkJqclxQBo7MoIVBtncMMxThOmyyCZr5hM2rayF8wUzv4Bo//HjktHQmR9B5DdZ2go6/9/Z
# DATA L05/f/rN6f86/VJp5Hx5+if6/xdnv/ZO/xWaNvTD5/Tvr1elc/4H/fAV3fQV7mfxmz+d/er0S4++/NaI6HxNicpl/gqhnZ+f/ark
# DATA nf0dPUfP4Dao53xDb/oDy/j8A/0gmjp/OP3q7Jc6M3+mW34vQj0Q23FaOs/BbAaDMo4v0YDToz/zHGn2URhTOknU1xCs4r31cDYW
# DATA /zzmETGUsSEdRTMaLcZWNEIPjlhFnIVZzCCbC8XjsfJP9FJN87tVVAfLiSo91VOctE5+fqNHkJsW1lnXMtcnr5OZjrkVkC67XHxg
# DATA LHzT5u535Tt79CtW2GG/ptx6rDa3wpk6gZ0dm+3qJXaw9h4y+kTjlLIQI4Nf1B4CMmkY5oDpiPwJ1yPT7adzzFQLu5W1NCeSMIdS
# DATA ovmKvs755rc5oLmmZz0tmZ3zi+F0dhwSuA4koAV3LgkAXpLg5o05/2vx/Tu5/ot6/ptx/GKeq/WQafA8e73rOsR4rBpgKZ78q9eU
# DATA d1XIg143mamVRNV4VGcJXqqEb0KpmlTVTclTFNheMlrORxNORQ6YcAXtKsGjmixbiKSBeMzyMgus1IIlfY7anqv4rByTGwbHMbyC
# DATA 0prROcYLRNyE3Sk9qBGDOld3mOEFUSxC7Acw4iSYzu2wWD+eOY0dp7HjNHauU2NnV6+y0zRnV5R8w5D/Moj/KgC/U9txajtObcep
# DATA 7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7Ti1Hae249R2nNqOU9txajtObcep7TxLajt+M7is2k57
# DATA 2Bz2nyO1ndW15500d7h2Ve1hV6bH72q1cgxpzUah1hutTl43Jww7QyVshMONlL0+J1pvMQ1In1P1JRmmyqg1WnkRnzpV+BpppHbD
# DATA a/hVD+o2tWZ3XOtUPb9VUO1p1ZrNTm9VKadR9xq17o9q3cao0Tn2/eak1q551R/VqvVRo31cr+Wz0PcHjV5vTSGanWpWiJrfNYWo
# DATA 5xPwu/6guarYQxXrNdr+SNWipZ5jHlhRz2ldQj2HLdZSzyHjz6nnNBud4DLqOc1BOKxl6jktv1VrD4x6Tr/TGw66mXpOq9Wsda5f
# DATA PUfZeJnN2PiFuijoaHebu2ldoKrOfqTUPT4pdRhJ5daYmv3R4c5KO8W3qQC3HdoSiKHuwtGCq5HbsVNcldtRE82OAato40PeyTEK
# DATA BvHJQdVDdKPq6ZbMCfRwv159hQ67G2jelvWTXK0XbsqtlYk7L4jhHG7YD7DqrZRK0rpIrazbbklZDTXKtemOkllGw+Tv/FCqGjM2
# DATA q/jkWvscjJirPLsxVWH05AUoxKnsOJUdp7LjVHacyo5T2XEqO05lx6nsOJUdp7LjVHZeLpWdaCj4DesesPhH9jexnTvKYyrHJb+V
# DATA 2Bb3Dx9bMj2PpN5QGXc4GZw6Msm8Sk9AfueTV15dfYcy6kPtUNRLVm/MblEHNOguxrmHSiTofRzjkp7PUH685NM5+q3FLFW8v1Fn
# DATA 4K1DaXzwDG1NBmWyUNY30A+vbfP4V1QVBjObovLiVGX+cJ6VmUbHT1551zp5Z4pBw6UqgUx0C+d83BF0dwR95yPo+QNh7iy6O4u+
# DATA empwI9/ms3BGvWDjud5ik9Nw5I8JaGHMacaWoohvo0EYpDnpFj4RDWZLKBexp0lpOJNzwppJhbfSFU7L7noGnYvA/Izw5UzOpyhB
# DATA 6VUIoc6Ej6/HtIvI35rDoGqX1Sp/vcKuMEH+pNjgFXG4/jHjMzdXeLst6D9DTsdkL0qtqt7M8m4AMVOjy+c8x7t1hxk+7adWGNqB
# DATA KHG4EwOa3MfkrpsI3dWQyml9T33efLccr2eWO/60+U4ecxXNbD/cfJ+M21x+/rSFVF4Ommo6d8GhNps7XMwWLvecJSB+btO6Zr8g
# DATA Ws9DnZ4HyCdd58U6K5BtcljfjAKCqtnykgXXxn/+5r+bchQzbtX/jClKMeaMg1nGv6qWEnlPWrIARQIwWsxUDFMwwTMXNdhKI7JC
# DATA FmUKZjOySebXpYEZvY8msdO5HP8HH+sc/Eeah5a5qnnxQ5PMnpBxq8PiKuZl98zs5LPuGtnBahM4w2VVFFMz+uglXeBYMFsK3WsJ
# DATA ARRZWy/URJmhXrSB/v5/bm4gbfTSPO+gGciQU91AH53E1EcTGtg8fcovVRCExqTFFJFIckmzivcOeXmAnEl8LIQUVAYmHACxwVHI
# DATA wyoaSPYPq3YKNbuFaq0nbxVTghtrFzMsXLRZ/vF/bG4WNcRIqwgdaD9OaDJies5UTYTlMk9zeszpyrzK8smbBehYA4EOwuA7pDE8
# DATA PlFNlMeRTM3OsDjnB63L0Rwg+slbyS7RjTVUNi5feIT79eaW0mO8NNXHQTLxeHdXNsSd4JqI4wyOwYVNLXNEDcPrFxjrQnH304FQ
# DATA aYTMHgue6XAKERxpATUb6IWs3BHNhZMDu2Ptn1l14snbJyvGjbXOk3ig//tfd/dAb8DJhom4BIsHfMK4mvKVPFBIm7tUMGb28sCb
# DATA LMj/jIME++RmoE9GRXs/EvCoHAxBJGgYSLdBiz95S+Sy+zx0lX/atavcj4dzrwezD9A62bAGH9+jKpqAywacMX3yPJgcMCN0MPhJ
# DATA gP05yuJTNFbCeDyaRGOcN0BNgaWCkPpni0jYasCCyMQq0oCaEfoKukquGJdqoDwIlIimDQLNFanuu+/HOvaoOYV49qFignEiqoxw
# DATA 0DEP4rphFfHPk2gHvRzkLk6c24XSLhFKc5GzlyRydlG97meC3TG3/3K7bLfMucmRzrFVkxDlEQe1Nip3P6MskM8Radp53ND2vsfr
# DATA UPFe7SVXruW9lkZ0k6L3asnVbYYdW4IvmARVvJqhxOZgUkliR8IGeRKbwEUWZFKqfSogPIEot6H5yxq65C1SkS8FLSAlg50RUoS0
# DATA yIW9xmoUPzfbZManeSku8PcR6ZoeQTRQBMaFt8dQgVvMglr4RnFmHRg6UcDqjFTUZhL1OGZCiHUurYV5D9C3h4244Ns8ztmDbGaT
# DATA yuLtquBEnWYdXrgLdW2hhisvE3i0k3Dw0cHHneGjbWtuHdatwz4hatwIUq9nHfY90f20maIzxcOno1RxEyrhvPcH5sXHBnPLnOqn
# DATA TF5b3bqyXpgtJGXLY5vWFu3lDXu1ZtP9hUB7YSlh01O58G8upr3piWKYshhm3fRcMXpWjApuXDnNtQJvskJOYU6DaMD2IAtNr93W
# DATA 9JWqWdS90C+XPaeiJa7OmWql8+IiOA6Za/09G1F5WveeBnUbU0nITL96BxVx3lQwWeY60PMrIY6Fpjkroc4w0qcKqcZj+y3hTPsT
# DATA mXEyBA/1TMqISFL/MatVC4YKlBo9g+fe1AMJxhbbPXuKIIQnAAayq6c+BhKXsUfWHQcSWuZ95ZQTEHdjgUY9cStebbhs3rg+aJzZ
# DATA Wra3EDqeeoyili608Pka4C8OSrbEAZkKKZ7ktAH/uxLx++b0T/TvH0+/ggzfVx6+sSzfN9D6+9PplxDlW1UH/J+nf2bFv9+pu786
# DATA /dpjocDfnv7h7P88/f3pF2c/p2f/oBL9WkkIfn32C1yj3745+9yjL1AkFCFAKBMiD/IcBAtZN/DPTgzweUD9ubF7GJ4QduBJ9CwA
# DATA da0SAcCoPhmCPqIHyi4tA0IDH1Zl7ylZ3bjHmgdqeO7pQUuP2YsZvwZdiNMjkNGX+Ek4X8y2SgDeA9WFN1ik2OxC/dkJAObwvh4l
# DATA blr/b7VZrk/9jxEWK6xkt+bsrahnfitchrMoJLSh739LXfDAMgQJ7Ti5YhlAZg9jSejFnP2/OqNFXcwpAe7ahFcvBUhjDRbBqc9P
# DATA oyEGHRaDZxFnbJdL4ofg0An57LJAeQBWWCENbv05tjAsmPpffkzV5hO990QbmoRUCYmzxg2mcdHRdEUWcHez3Ix1Vjre0xIH3L0w
# DATA TiTQIYSrQwhaGvBSwODlCALeGCi4BkywEyS4MCK4WUAgJlqsDgMDnpledR2SgFap1fLXhixqcTEOXzxYekdJMFgESvQvzVYfQGOY
# DATA X2NjqcH8osRSNn1iaf6YQ09Ya2NaxHQW9uH5DRTbSRzQ+HVm5qYCp7KPjipwCPkyNsByPCzDOHmcJRuqeGCxxfHZQJADYnSsgKfy
# DATA oLTVUPxZQpdSXktVra3gmywScmb5RlN9Fe/9EAJyckE27d1fAIYk8eJo5C2m1ExzOcPOL06djKCTEXQygtcoI7izG9ppknRRQH2j
# DATA c4TLTBGucobgVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWdqqBTFXSqgk5V0KkKOlVBpyroVAWd
# DATA qqBTFXSqgs+MqmDYDgfD2iVVBWsdP2wEz5GqYHEFeidNwbx4Xrdhiee1q0Y8r52v10E/bAyGa9T3Wr6tvtfI1Pda3Y11mzXMpFbt
# DATA eH6t7dVqDa/T9rrNcq3pe7VGjdqLrvptr9MpyPK1W91Or7NOli+XZd6HuZpfeqEleVhrm/w28wKT1bDVb6953vf97Pl6NZNM7Oz2
# DATA fF1eqeqr6Wf1tdvzjaaV/7pV3zu+v9mxJB8b9fZF319r2e1dy/Jf3zH/tr1I2/Ljjd0eb7Xt4ttijztWvzyiit/qXvT9+dqr7vD6
# DATA i4hESifRIpEyllkikf12MGjX8iKR5hEjEulX671mNycS6fca7VYzE4nsVwfVwdCIRDb6rU6nkYlEDmuDVmd47SKRU4zn5fTBMlvn
# DATA kCOUx+EVrDv4VqhDYy7GD+a1GhHmoI+8jGYzmNav2cOiKtxOpgLuojy+t1Kx79QoZzfFylxG9aKH0kWUFtT3qCp5tGutVVqWqqFn
# DATA V4u6zdO7WvJ1o2et2CefC7QWBB237FBQ+xGkHOWUfpiEByC93KzSaOqhVCjuFuhXbOTS1vbiYIppMsGDK2Yi8MnfpaY4BacC6VQg
# DATA nQqkU4F0KpBOBdKpQDoVSKcC6VQgnQqkU4F8yVQgV0UcJ8HRHUA9GtVxxoyKfEu+6pMsqAQlufiezSiAXvUqPU228DY2RO7V9l/9
# DATA 5JX/+E2FFQ/vreUZ4Gf2JP1gJocN8EZKZt+k4yOdf/9C0nkDPZ6PL02C6WIYME+/nOqS84jUnWdy9A2HqgKRXAgf0o18+JPgQEqu
# DATA LaeQmDuj407fu9P355y+X3OEy53Fd2fxn+Qs/kY+zms9oy+MiDEfRM6Oe4tbec3wcz59+pib4OoUbwcaVZOFIR+QVahzbzLZVyqJ
# DATA uodOOQCSEfrpJMywZi4YRst2M88kOYmmsu5VVayTvAqk+Cax34Z/3aynaJyybSoXzbeViMm6fc3k3m+uy7xvZb2Ty3i10tycdePv
# DATA 7azri8qO9gbhURLSVP2cElhpmRLY10wJWmurv27Xfs3fUvkbGTp1L4FFywDxvLJzWh6X9RDpzkR6sz7inoN9mDfN13cZelWEI+u9
# DATA ZdbJ7RuYZF/o86W5w3QuQ4k8KfKMxiSyNPjm3lKkHHPjkuYdYP4KnRqNIwQCFUDEfG8msGEQYe7Hj4FDmCk1ToKlOB5pTvb9qSbW
# DATA OFoE5HHmYcjU4IrY4jMa4Ah+4Wi9IgVZk6MdCDxfvAPrBa/okLVD1ucg6wJocqjaoeocqt6srfQsMV/le0Fg6suQX/0Q+nuG7Qir
# DATA 2BnXEfPJICReMvxNIl0cTqJ0xhQ03kdGXYXBO/PmhIjMnYSszFry9J4NeKVwhmX8hB6B/RQRdV7BcYXsytxHrv/tSFEfjeIk+mls
# DATA KG8Ug3/gpcEQ+jphQqCIKZhMq6SzOGNIZ4oiJo1Ss4gwSJfseUfxJAQpD88mCPeVRCdDqHhwL3lrcqwRIAQPVinVFlYRFBs4tips
# DATA mDLksM0g1Hl/F8Q8+QEQWycUaw/0ILMB0WCixTRgYEN2VfFej6YxbIie0TK7GghMw4dzBpK8pIIKUuNonCJspUZYBYHEBCb8Mkso
# DATA dB2YWFu2v7KFEcbxkS7hhzjRLO0mZpWbs0VYkAX7R5SRFRndBaHwGi8VWz6P+OkDsbTMb+hNkUL/mjL/6xBU7VwIzUjKoqcsF+bx
# DATA WTDIbaN65+m2Qn0gdF7SK8KlosyCp55NeAiTMgormNDP9rL24ABgBk6DuSEMy/wR1QUZLJVRJpyKT4mqDLtcx9hfwqaMIzSJbdDL
# DATA FLFxzs1DSmBO4DAaQA224r0Zc5eE+zPMZCCBU4BxiMEvsXKzooDEyOpc3leTl16gGnthMeib9RSjSWquiJNYygVNsq8mZ/nn+cf8
# DATA 1EsvTuWmVVWeAqnxLBvLWLFALDcTtVc0+0/0vppRnhgHSyUdnocqKY2EV/tOn10oy/UMoomMP1f7BmxTvPu+9h0o0yyc9qPx1b6F
# DATA 93C/pXuQXkKzR9CrfV9TBCyGodkzRB2PseSUelv+XbcW42vToH3x5ldOidZNrXanDHYTqRd+InVR6dlni0LY7Om9Dg3TYmVfuYLp
# DATA Gqbj8/VLxzkFBeEA5jBknld4i7zus8Wj/DxSiO4ot+DlNpZrEJ7RrUq9mMlGZWVynE17S94RGJqzOQ1mYV6ACTC2Wpl5aJ+mwDZ/
# DATA rLC2YtKUzguz0iyaUIgkaPwtBLo5qyX0chyeTyQNm5wEMy3ksFMbrGnRD5KQI+o5Nuw0TFOtVfgSQbdM4aoXPAiTnLzVv5x+CdWp
# DATA s89P/6Q0qH7PMldfnP0fLFf1v72zv4fM1OlvV8Wt/hlqVSxIBR2rz8/+0Tv93dmvTv98+uXZLynRr0re6b/RLX+k7z/Hd+/0G5Ma
# DATA VLM2C179HLpW9F+nafU8KNmSDeN5BBvIwJgCO2C5Z3ERhLYi9gQDhCZAV64GJ8zJJKQx5aAFj0tDJcwzkEsxxjjZXysaeTRypBzp
# DATA 2iph9To20KKfhBgsnICVDUBlELhp9apii1yfdhUooQeF966VrGITMze+yQZ3PWJV5PVmatMvrBSbhONBsOR9hGQfD0InWHVeu125
# DATA TtXr6AbcArMwwVlRZqzHcbwhC2zL6UuPsDu4TNQqiLUFT6/3gyz/KAkHUYhoNDQKaEwNE0S7suUUNS5GU4JDC6lhb7JIZTwTGLYU
# DATA Ve9+NAtXVKx2sdTNeKbQ9Z6WetUuhXC6VQ4FXBoFaJmqSzj/lyLydEOO/8r9/k5uf1evf1NOX4wxX3rj5J9WZ7kO9al8Eb1ROJ4B
# DATA nRDwgASzyVxW4GS0nI8mWJGVoh+IqwXRO064zPkDpKVRLbI6SgMm1IzeIYAfHJOfTHV1JEJtxlsPsCabLJhLkfI/iYwu0HbtKbU7
# DATA AhGmEEvUIZ/pEkfMud/gzCXEYQEClidiX5AKhCij/w9y8IL3AepNFEoKiF/CBAqQmqJ/sKcCOE+vkS/mMeih+qzU5QSmnMCUE5i6
# DATA PoGp8/zITnOZ3aHuDaL2y4D2q8HsTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWUpJySlFOSckpSTknKKUk5JSmnJOWU
# DATA pJySlFOSckpSTknKKUk5JSmnJPXMKEm16o2W376kktRwOGwO+s+RklR+5XknHSm7UvyWV293Pis3yrVOx6s1G2W/6tPfmlejfxpd
# DATA j77ma6gfdnr15qoeVLft+VB9qnu1amdSrvn0T0N9LQhBUSVX+711QlC1riRM5Y/IcWvpo7olvVRvtqymVzpIIkqUF64KG0HYDFcy
# DATA 2mjXPL9DxW56tbo/qXfKtUZTfVvJZ9jrDdfms75qX9Wm12g2R61q7b1aw/candqoqfniLA2sZsMP1yW5arGtBuW0XvtRtzGpen6z
# DATA TP/UOhOfXkPN0sHnst+hL6s/FF7a6bTqfn/LSy8idSQ9REsdSWezpI561XbNH+Sljob8P1vqiL4Gw2pO6mhYGwx7tUzqqN2jqgqM
# DATA 1NEg6De7zUzqqNNoVmvNa5c64h0mZYYetpaQymx+9lmDJ/Tkv9TN7cmArWkkM4NtIj/subI376A+lAvCtUwQTpbeVgWKrLRXA/Ls
# DATA YWXbHD0UPthVnEgjDb+YgHcBf73lse3Oe6MIkdWCdizQEwi9uTyFxm2jVduqafP1s7k4TknIKQk5JSGnJOSUhJySkFMSckpCTknI
# DATA KQk5JSGnJPTSKwkNlY4QH72iApdO7gy/K5dGy4GsHkLsh8BNKTU/pQEjSr66NFeXIY3I6rJWH3ob6bKC0PBVqqEj1gf6mHIoF0/y
# DATA QkTq9/uUPP+crv35nSlIkQAW6H1833LtfR/F82As5/v4rveC+ajCcYO94asnr6avLtXNts5QdpLFHZV2R6XzR6Wtc03uwLQ7ML2Z
# DATA yu8ZOEiNM6nDzMyDpRfg9xy9+ZyZT8Se0QKGIhx2U8LPoM0bj+OT7Wd9J9FDPn48S+J4qM8fg2fcdFTyv9iKskjC9Am4zckjJksU
# DATA ZU5VgvLp45b3vHQxw6AaDlSPjlKjfETIRgkbJeTwYJ2g0xtHcyzixDR5SJkJW4RM+sli0jsEN0w05fPYqTlUPUSw95jP736MEG6O
# DATA wSRhTndh0E77ccxP9Bcz0GzLueZtDNpvAEMkS9lH57GLyoo2BMk6WACRJLfqNAwHqR7OpLzpPBG4TO04iscDPuuKnFNhaQ7MdOBo
# DATA lSF+O6Isj5dMFG6qzbSdMOswTTpOpWtWdC4DJnLjeI6i06VefDL2gnEa88HgrRThb5N5c9eRY9v01jCxGo8Jm3uMNrm69M1Rqk/R
# DATA n8AWMTwzuc8Y53sxjlc8ZlTPRvI+NqSEoEePxnwyF2fj04r3BrM1s+16WqAG5kCZR6oobTDARiBOyxxDVKz+wfw8UneuOc7zCTkS
# DATA wyuI7ag4/+7hKA1eRl0nmPDryNFx6yhK+P5iLo2LbTUzdRpYeOLNeW9cGUdKhQtm8VPQ1LM4TmoYzR9IehJf4RQJGo7tKonMee4g
# DATA mVyO1/x1IaJG1VHnvzCxOTrhVTObf4jKR+MNEZyW0ekaCM0zbUshPEJTMBD1Mj6Ca+A0N8yMDGqmqu9hmIXPuwaK83s87BuspNgk
# DATA bo4J/MU5yJ0l4mYUbkaRn1EUTcpNK9y0Yufpw8bpx/VNK+6jKjI5HMmOnlI889yANyFRKoE0usyRL2/v6DxZTP2AGbDMhUydo3oZ
# DATA QdLqZlnPLLRHt3xff/H2vn1eZu0HTYZzFzMVz866PDeaVpa7uyqocryRFUrG8x1yqW7PJF7V9xykWsmaXZn1vELqlqxJ0JN+zkUl
# DATA d8ikftDk0lzIcG2lfV5G/W0Z3SiEKvNXeCurpz2/aqjS1aI0T3ZkOEvfprGFeod3ZObiJa/V+bZn7NabEKROvXpD3XOC+DTN8mki
# DATA HR4lGCj5KS2Zhem36GbxjTwc8VfFwyYzUyNyGjFbbdQ3Qx3eGD6UNRM9ZcAyGCb1SKtAZcb0XNZYpglsU9Eqk6dlFQKT/mxaIrlT
# DATA pw9CzYK2g8rpi4O9nfqOw97bo/kOaL+QQPuiKjtPmQiVdwBnG2RXAagtQsOkg4GOYBu+UCnCZhWap0qf+lzQCvJ/r1jTqED0etWK
# DATA RitUuWv1jHYgr7X2UWcUtvgWgrgyDoYlo6DDKGuRjhTAKtgpdopLy6rd4rdH9btvJxHWbbBLkaOIdAka9dFDYBiO/st5LlY7jPJw
# DATA hyaQmAWG65ZdFKumEJkKP6k6yMBbuBTkyQMYmpZaEVWDWkx27Xzfx5oVck74rpBzod01iyqUO16/MH1COEb1sozSIMVxMmzPtlaL
# DATA mD6Vl55wFnFLhtHtd8wtH2ubxqz+y/m9j5UgtUCnp89hnhw1yC/s8ZLJ2Kz6UR6V+CRWILAItjmj9LJ19frScHdaykEE3PrQ4bG0
# DATA g/7p9MvTP5x+c/az068g+nP6+7NfsagP1IN+xho+n9NvUBf69ap40MrDp386+xXkhn52+uezz0+/OP0d/fhL1iD6uuTRpy9Pvy7T
# DATA E18haY/v+YbuoXeItNBGMSFKHW/5gt5ANzpBoWcfUf8Q/GW8TsyjiVILW5ZkQRCXZKBVu1OT8Aj6y5rOWRb+lb0a554waXNOZZpG
# DATA 460aQm+MAmE1sCjDnY6Qha7VkHDTSkLr2uX61IR4Q8AonpkbP1YX1msKDaNsmH47mptI8BWrCYmoMeMFiRVZij4vu47QLi125WpC
# DATA 9zwRXocQeHm+6IWm5SWCH2EP7cSTneAV772YLGBqhBCpEY/B9w5KD6wRMIcHYFmgNrsE+DyWTR8JwocT1mOUYB2DLxFrBElsUTxo
# DATA u0luBjFr+tnTkg7aXgQnGuQ8/UU8vdYJuqSDfzlCZzfl3K/Ft+/k2i/m2a/fsYtZrtZAttH15nrLdQgFZSUDiRYlkK7meY6IGzZr
# DATA 6s1/Or8LU3Y+5MRyIroBoQAT8e+sb4IlMFZbUVtC+S2TYEqlS025pbQmeZEZmsxoCJvOd5INAr6a4yA/6oFSGiY02mVOP5Llfr2w
# DATA hWSYTI5FjIwCUBJKVRlJ5KUIKpcsTx9D5iceinQxXkSG6N2fo9gRRzyioUe96oGooZzQQIE9g+iDvMEgQd3pgKhTD3LqQU496BrV
# DATA g3bzKTuKmp+PeW8YvF8Guz8pdHfaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3ktIOcdpDTDnLaQU47yGkHOe0gpx3k
# DATA tIOcdpDTDnLaQU47yGkHOe2gZ0Y7KKwOq0P/ktpBtU6936w+R9pBq+vOO+kHHZki8y7CvNbMoBkOhtVNWjN3b/ejBPhfhH18KYgS
# DATA 9mkzSQPTG9RqSmEod3ur2jjndkvnh9L26B6PfivXuvS3Sv92m9+n6+Nat0rXWp5fa9C1VrndLfsNf9TovudDsKjdGbUbk1q9WW40
# DATA R611OWn4mzKuBIxuHeUMqOHXkBl6w6Rc86rHItGzpRrDYa/bWi+RVF0xT8pz06+OWo3qeyh1o9s8blQnjWqj3KjSp6IEUTdo91rr
# DATA kvYvrgYkNq/VgKT7WGpAVIx+u55XA6q1651G11YD8quNTnOQUwPyO816K8jUgHrDQWMwMGpAzXq71wkzNaDhsD/s9K9bDUiBkvWB
# DATA D13WAtZSnggb18rbUYhHN8PtZPcWhX/MRGndpEiH0TDXLTUqDdb/8Vn/Z3U9qpXPlAY31jAt2IULQjUeJOUjTI2hZ1EdhEcla+3d
# DATA /uz53dnD0rfq1Wa71eOw335pc0rdCyals5zOwv5FVYk05kX0cAVSWStymxfH1VK4xITLKf0wCQ8GQfJgs/ZQVsMlO+ubMUcB9ooN
# DATA MXZySkJOScgpCTklIack5JSEnJKQUxJySkJOScgpCTkloZdWSUgp/XxkHevKznPnz3EVZXhEN0hOeVMdaXUh7AhAN4I6T39SYTGf
# DATA N+IJE6CvHPLm421YShK2qgAHVeKpOr6mCWnzB8Wkj8pETp+0cGec3Rnn3FEbd9TZHXW+5FHnjeSD13ME+u2IuS74LC2HIIunZ/VR
# DATA 6GeNbuMm+LiVc4HpkL0qynCUcq8/OY+i2TxrBqzsiiFp7qzl5m7aJM21WjVP09zcQnXNzg+ULmr04gu3BcsaFmW5JyO41g/djnkw
# DATA tSmkW7zc8yGNfUpeiO3k9q1YkQSueaLF1UW+xbvlzZPwAXNFnvtYk19kw4AJAA3TJ+efvSWl2YGo+i1tnzBZDyb7/LJUvxcG6QKk
# DATA 0ThY2w+SjKD6/lwo+WgkieO53CDHmkHrExyB7BnxqBPyWRXvh+zcxuExGQ0GQAyqE5U2d2MlThMnhngoiQlOVrwPeQFAoJE8wHyL
# DATA itiP3MkSDU0NEc1z9NUQ08od25dzpF6ywBlvHLkOcMAeHI7Gn4M/kBAb2Sw3fkqzs0U6C4X/kBmzg+liCEecYC4lCUIXaRANh7iy
# DATA 6DGfegQ/TYmx7M46rKdICKgI850Jrl+Uc76O3trBVwu+Orz6UuDVi3JbP2XKHl7XzhZgt3Nb3yNvxKCRASTj2DSjomAdhXQLx/VN
# DATA k/08F3wX10FrvWrXV05tvZbT6bL01tmiv4ZjgigU9gmhLMo2l5FaM/xZEqQRQU1eCqLXVbzXhTeIZklCVhMGU0CUj0EiJHQvKZwb
# DATA y4yKgiObG2AUoa5IEz8ThosJ8xCoe0Bv0IohFzOcH2giFsPqZMLhLxfjSa5mHBhyYKgwprponovm5cfOjSjqKRMash4whIvj8Vh4
# DATA 9ouC3aqfBGlG4Vfx3hadbkZJ6+j5clx+syTuhwOocQsVXZx8tggllvMk+tz3IiPqbNR45+RBtSbgJJqL1LR4Uo+5XDgHC+7kR8Hi
# DATA iLzmh+SGtVpgiRMQWCLLPUreAQNGMBwiKMahkizkafz0O1P4+7no1y6UWkQ46YUDkKANwl5CHllUkdmFMgkgdihtlbIW75/RM4oc
# DATA cECmgDgocwoqaJBqdAHmOMRrEgmWKvJpwgCDcdgLkor3LvATsklGSpUbKCGwQYABBpIIvbEQr42YGG8dkSF/TC3WQgnJplC9/owa
# DATA PhqC520SYu0v6m8VIx8xqzUbz3SOCA5HkU2RP4YoRzwcekfksnQRZZ+kN15QpfYDMDayHUNePTgJlhKY0vlUbZjqsA5XH/sBSkbl
# DATA nOolFQZuxJeYhftQ0RqCCjPhkwXKcI0554Q15rAf1hvxepSBcGPUWZWaPY34FtCEsz54RlQNwinTswjGxFT4CMokTP8Ujennko5D
# DATA cQEysZ1+kCRLZm68R3UWcNxOJSQK8yIep3V8jgOm5Msq6f0w4lJJnFixXyIkdxTHAyvcLm+NqaORNxxKX8s34eXEvtGXl8z6SGPM
# DATA axcW+0berlrsW3B5JB1c8RdGUwjHh4NrEP1+HZr3ii5UbR25Bo3vjwsspNfyJhb3fhddQ8YY8muyLScVxZyrfRufAvrYqCRihWgW
# DATA RIn3ANHiYLV016ko/mJMdSxxmThIBkeIrdvyMv+vkpH5hkVdoA7zpXf61em/nn1+9qtVPZl/oft+f/pbkXzhu1j5Baow35z+kT5+
# DATA wVoyX5U8oy/z1ekfTr+AXM1X+Kmsn/rKo69f6KToNnrhz89+ocRlKB9nf++xxsxvoU0DFRonKvMcyDROtWbXSixuFsaQgFaeey4E
# DATA 02/o+ZrEPY542zacnBINY+5ephfOlLuM46PsaVe4mA62qszc41uyNzuNmdxszowMN60ys9ou16cxwwU0d30PROJU1+Nh8b4BuJ+N
# DATA oBf2+86TYHmV0jLUB1LC2IkQmNNMA2iMZ2JoCCcus72prlxVxgxCg4hgPJ/YE6hD8BVPgeQ+euixXXgf8vYACdseYX/kuk3lon0I
# DATA jnbN9I02m4Zz5jTH3g/y4emKhsw2y9uMU1b60NPSj9mWface41z6E7l0LSdzKU/+csRkb86LX4MT38mH7+jCr9uDiy0Wi51tm3yK
# DATA PeY6JGWKBc2UZQznRJZzqs0wUBIzCL8x3QAiXVNq0lRWa1EMo58hbhXSE8dRwnIxaCwtK0MlD1JcxJFxoyiM1VBxrBcQkVkCbXFs
# DATA V1I8km1mmCbQx95YIm5HScjnAaTa9VY3FVsn7w8qBP5+rh7JIfw/V0liYYa8zEiYOLEYJxbjxGKuUSzmHJ+xmyT8ucj2RuH5pXSq
# DATA nwicO30Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGcPozTh3H6ME4fxunDOH0Ypw/j9GGc
# DATA Pswzow/Tajd6jeol9WGGw6E/GD5H+jDFNeed1GHsaqlXvVqzPaq368d+t/F9+p6vkV673W4MVquz6Xu1TpUqtH3sN1rfp+/558g2
# DATA Oz2ly8JtKW0lDbcUHRY/xyvR6ObbuNEoZKQXdtvFBH2/ftkEB9Wu326tJNjxrzaH9UbtanPYENO5uhzajUJteQV1aDXKBRPc0MpW
# DATA o1xJDu1GuZIc2o1yJTm0G6UuiV9dT7lgguf3lCvJod0oV5JDu1GuJIe5Rmk2rranXDDB83vKleQw1yhXkcNco1xFDpu+1Ze7+Vau
# DATA 1QspqguJqv2i82+F9YIUV6vbCBprxdLWiY41m3VLdEzST4wkmAVSdKor+ml+88kSaHa6VgLN7sUTyBWh23rCIuyWwEX0zASjaT0z
# DATA gXuWnlnQaDXqYV7PbMj/s/XM6Gs3HOb0zMLOIOgNMj2zdq/VaraMntmg1a8FnUzPrNNvBP6165mpqIfa0GBmQhKMJyzJAQoreqEX
# DATA qc38rMMrlWsW/fMpF3XMvhcSiI2CkuSksBdlTXJ2IJIXefKpq3Xf87Nhpi/rd8np22lyfBTutlTU3GVx2kq1uOpsx0y0jeTDzr5M
# DATA 5FdWD2t1a5FY3Vvz81EYba68x3IUDOITXojBilvV0zZn1W2XAxY8KzazuQ376fQkVtV2dbMGml2n50Q0rNoq2CRPln0nhOaE0JwQ
# DATA mhNCc0JoTgjNCaE5ITQnhOaE0JwQmhNCe7mF0B4p646o4e4oKTN8pkKXuEjqIo7uoSLkdmHdvEMDG9nMHkwrulM9jG7zE4fRq6/u
# DATA P8JFvu0wGu6dRFNCV4TDlrN5/BpA/IcQxZj8iNPZf6R70OwOC62xEMhew+82uq22323d4iztf5f/qCz07gAD/pBm73VfBt7a/uEg
# DATA fiTvKL5ir7d/+JhpM/d6P65+evcOvWv/UCjfcOHbnPSrtcPHIYF1xQVn5UX03zjBPZWPfbpbsY/OFuT11LD3WLIH47ijfv5JHE33
# DATA eLSiGoQ+HDrDq+pHWaDd2wtKPWqO4NVeidBjhuRVacfRnY1odhyhYcaRbZB3pHtQu9GbpGw0c8RrGePLjAAHyNHvZ9hKMB3sjaP9
# DATA Q6mj/O+8Kk0TdzUU361V9/M3wAWr/LyBeytyepqM7bGWrDNHPx2zimNWWWVWMYeBHbuKY1e5ILvKRlLsa2Bd+RB0XJoBZBwz3wdz
# DATA dhniladL5HUT6nQMBeiqRIK8eMiFOUeWTj2UjUjqe45NdkWRrmYJ0rVsObraFjE6hi8wfXzA/ANNURCjU/dkYnT6oRWNuJYk9VAg
# DATA 0mYtOfZJbyG6ft6dNWEDJgR63o3MsPvRSTimQfSce/2qundKELhw7+7SdWze6OXcos+tat1faY0G8UcpoYdwYKj2DL0OgSxDiyPw
# DATA vUi1w0pyu9H2MImNl8aLBFq+Q5FTAf+2oEZwOGT6dBK1IJA4VTQ+VMSlpw7dG7IYeucKW8yoftfm/6Ey1alhxrpRGJHZtWlt1FUt
# DATA MN5Jbe5FYAzJfIkDnQ50roLODF041OlQZ3ounnxqXH/3WWqIM8khbkiOwvwN6DSCZJOon8QWBd6CEarivwuod037ULdY5b4zTjHr
# DATA UcoZapESppLrx5NJmPQj7QMZuSYhVlqwcWFn7j8u2ezufYlW9ZaImYXYZQI3agSURPuXnCn2Uqzh31Ln3VYhqgrPwhL5kwKnCnPo
# DATA HzMAZK7wwWdIp4WcjsqfLDcI4aDO/FrsaWK+0AlSn/PI07rDDJT2UyvADkFT9AVoTcl90TYcqMH5mwzgNt3Vj6G4Qd3lmG9+I/u6
# DATA +Rk2Itz9AT5sQZfimDXCkxCqDUngJLbAu1wLY8+HdGh1tDOTdKBByWh3cMRaVndUXdp1UZAD4t0wpp9LMJitKVnw7f5/fv5/tUwp
# DATA itlWNaugmKKqJANJ5ksBY4Tv2DNBk0cjSXZCNO0rA3cNeL7o3RsMQI1HT4sWUB+djayfJ4qsnwztFTzI8E+8IyuiaMVkYFN6S8V7
# DATA PZhmqoDTgUxK5ae3oQiDl9Sr5GSNSpA+dnKpei1YzyWqt7G5enO2KLUMvCwYngoyD8a6nu+xngw5iVlJak1PrLnWAmwCmEeT0BZl
# DATA m40XPHum+eVCED0rIKmIvncvmqCuhoTW0hHEqhh641LNx9dZnDJEr3hvQXwRrxlEaX+RooE4JVmUvIpaNv3tovW7uW5Vz9W1ihGf
# DATA ht45Pug6fRN7ewKv/h+/qUMraUB1gsWDKfTMTyAfRLa1oLqjtpApfurVqEG7CFrI+ks/pDlIxfuAhmyaet8TwxbzhQIU6yTxeUUP
# DATA 4Y1D73X7DpwhlHAJz6TVJq+K9336GrIhU/tfmSFfuoq3jxC5av6YHC1NMiiJRNexgbND6vhl4XPKtMDAHUj2BWOaSR3Kik8qY4Hc
# DATA DSNFnCZQ0uOYEMqD74O7FCcDU+YtDUwiwVSLUpXkZfQbllAkb1zpR5FQnkKP7DiKqYeohwMZeZ6NwaN1ocHjrxcRr3xq560bQSqY
# DATA 7Jd8HAybDZAxkAZGMh1CtXvpOJpRfXLn4LEFQmc8vekxv6mOCIJBFV5dmFh5aPKOwrk0HVchFhLTeBLiwtEi5IEDT0dTmajQuDS/
# DATA kuHj+p3fG+yXoIkUGdM2w6KENeYnsQzIUrUYjVOR0BSi5DBKyLudIBVtx0xjGxmGX5quo+snqucTFmRWZ7yThiacVqTR+lhN7iht
# DATA PDGJsZDLcweMFCw7IcMLMGuxcvNwRZaNbbhirkhl3aUOphZ4NZGw+G+BihZ8pe424o4njVI5T+vpRQi5ZLMtF3JxIZc1CgouyvLi
# DATA R1k2BlCeKUWF3FGBVU85trUWvHE0xxFnZkJhSUyoWCpvwiGY7EE+T8IV+7QlGJ5lrvLz9JOsgx+yKslHX+7epoG02N/00ffc8bqO
# DATA nOWzzuXLhWAsw2FRTmLlSLr0334M65C3Lad9nRXF8pjF3Wwye26PNcIc1nP8hcujVmJG/t37jMmNiUAEOZguzarV9+MTyCEvle28
# DATA 5vGFBaJThKpe896g+0MaTAGGAEIyJPwaJmHRhA1ump7I7GGOjXYeLx0z/36kFF21NhXEaAPCZtDHBXcZAa9e/DBc0YvKW8vbEQtm
# DATA cgCSqmPRn1MhpdlfhiUnW+cyZj1uW+Xyn1mW8n9BcvLs1x4UKU9/d/r16RerCpeFO/+cCV7i/pJ39jO69hX995vTr72zX579/PRL
# DATA PIF7v8LtfxAJTLr9m9Pfnf03iFd69OFzuu2PcqvTsXwOIJuXctw/UQcQzViPQvPknEeCiie75b10IRNW2ZDPurXyIHdg+Ax2JhwR
# DATA mMo0aogJK3c4xMmwtDDizfNbVCxfFxowkcpwEpZ5CCed/qYFLAtNcn3qlcABx9ZwrwyPVdDlp+ITygTNEx8qk4QJThERu1JBS94t
# DATA MQpSjtdA+kcFyhWCcaKWu7bglctb3gMuPRKsYrSjSzxsDhBg0wJBZswSoP1mNBxGfWzIx7Zl2XETag1wfes0pDTo50TC/SuKljvZ
# DATA 4GZYku9dT0vXcqdCOIFL5+ufwNdrecuLu/iXJEJzQ+79qr37Ts79wr79xly7mGWuGjKZy6fWb65D5DJXRkzJg3zBsK1UCoBkJ7O5
# DATA uMJZgqEHOnWjoBfxwt881a1GTxwdYYHlAZlBKvN4smO1zI3ptnhm44HHERkklr9E4S8F41+yq8QlqtFoAmLaQPkf01CPM2xYA1HS
# DATA jjr3vO11RVZSWVI5BxZkQYhzyRQpSAV1iArAymdanoVJmVEdtcBiwqPsoQUTcCOyXCbAthE2OA1Mp4HpNDCvRQNzZwez00zmAnj4
# DATA 5qD9ZZD9FQF7J47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47pxDGdOKYTx3TimE4c04ljOnFMJ47p
# DATA xDGdOKYTx3xmxDH9Vj1kza1LimN2w+5zJI6ZW3neSRnTknqrNTOVxXpeVaxdqPC6/C41npcsa3Ra1faaCofsZssfNRqTcqPh1Toj
# DATA kTqzhMeKamSZ8Fh9RfStauW1IKm2ktdqa1Nee71Wpxms5NX3Ka+d1lXltWvltd3ZmlclZrc2r41eh3/N57Veq3o+2e/V5LXeuRIb
# DATA aPc7raC2ktdG9SptoNG+EhsYtINBa9VeG92rtIFm60psoN3q9Nq9lbw2O09uA1ZylFqj1R616tXjWuv7nYI8Lg2o/eblROxoLNUi
# DATA djIsWyJ2jRYNG50dROwGw2ZexK4RNgbVTMSu2W41200jYtfv9MNePxOxq3ebnbZ/7SJ22ENVltUN7V0bln6dpVbXYcyZ3X8xXbpi
# DATA 0LWeLbW2JOjKKfM5ld1iqa1tsVQ9J8wSXV2VUbFmPc3AREFNubrNFXU4xNSw4CT/qfPvRhcumpJNeR1RhhNjaOTV6ZTVrFPZu5xi
# DATA nKwYqEXctU1gQnvFeMFGsTmrBbZg01WLcfpyTl/O6cs5fTmnL+f05Zy+nNOXc/pyTl/O6cs5fTmnL2f05Zi9UUnJccyTCv1d+cqH
# DATA 9+jrLf2rCM0x2PzklbfU8b+BOQmJw3qsZMaabP0wGu9x6qysJvyZaeUT+t/03hy3SbLqByXApr6xOIxOd0ATbo9P8KxJ/FYxFU7G
# DATA ejRlj2DkzhwPojtov/mgvTtg/wIfsL8o++Ezc/A+C2xtZ0Nkkjc+zTolD0XIAgTLI/q+jQvx6Z7Tf85OrJ7HvpMFKq+DG7HAQnDF
# DATA xIhFHodzWBHvKYEeJkOgWqU+lHJihlrogwWiMbyDwTtaQBSsF7I2WGCxfoP3gCbr8NPe23Q1Bsm9Zj8UmiiWaFDsCmS3sSZwlhPl
# DATA bOqKvAHVz2fKcQ69JwaBp2Fz4cOZTCsUy3SR9XArk1KhyyF6bYtfMOv2/Zg83UidVpfNr5p8+/0AdIuGpj8JT4IEB+oVoehJMJaj
# DATA +YEyUG+MgrBOAgfQoyARYgrJfP489DxgktQfLOYokjkEXeQoX82jrmWj2jCVlmAVGx4gsAnDw5dBGBgq9SBllgZFrBWwPA2fVo/m
# DATA W7L3DlRvLpA5jCImYxaRhjYkEGCm1PhBogQM4nGq9BiNmg4nkzzwTjAKcX5x2n5LJj+Q16ypxJfoxLqdisPIDiMXMXLBqhwtlaOl
# DATA ugw63ojGr42u6nsR9wEGCYEietIMNlRjDyzuqhvmRLwJcWAJ7rAIDtBjEqLmwFK5XR5YP2ZGJ3MhU7htVM+TCK5XBcjuoBIsUSdI
# DATA 9poAE1/ikBBefk6G9fMmw+ZCluHm+gxLHlWWa8UsVzfnmUNjtunCtPb4xbckMrV/bjXnVZj19yzP/to8Ny+bZR0woxveWx9zOyfH
# DATA WQIm09Ylq67XZtvKtTIfnelmLs8bBZFfX0TjgeXRMFo8v7rI74kbFu8ezPjoDS9g67mUEU7m0YtPiSh2KCn+iB4Kocd1zxuGJxzS
# DATA 5sDx3ERUwYO1hkj+KGGiOuP/p+Gx1rwyFGA/VOO6HgohuBZAFh37ZxmQV7y/IaQw4HkPjYzWMEuwf4CdQcK6pjUyJZQtAyl3FiqR
# DATA vJmhB6Z0NM0QHbhovmnK9gKDcNu7OhDuQPhKoHoFbTkc7nD4Nlj97NDGKmenuwHHwNAXbBZ4yO2QrzK98DhzdYqitJSxmLKrMQSn
# DATA 4OvE3ip4HSQ+E8pOuFcVRESfG4ogSrqIRGZGDoNs4ly9tHpy9lLu2KDA78Eo9CyCvPPA6Sfvop885RgqnpBo6uY7JZwsUwh82qKc
# DATA rMOKVvAPKrbPvoJyVhsXlJH8aLOEpK5XEZG8l4vcI6RNJgNR2iREMxUEU5PwiGrMxGc5DiuSWPSfIebOin2WLDLlG+m26TyiCbOs
# DATA QPBcueK9ESTJEqSs8TQfHk8C1mxk1DpPlipKzKSs2AOZSMYQM4+nOk6uJg92J81Wf3QXyVaXzB5I8fJbim/qV7Mo0gXe7MsdM4DG
# DATA qZmJPJFWaGbKF2zmtzY3s+4UqplN0D9bkpG9Fjxi6IZ+F0MsQE4gmqwJIXa9ypFakvXCBSBM0bz0Iomn4/hkvBRK6ISZjTG4wheZ
# DATA pR5qc97AhwFyZEbFJ2rC7UW7sUbMjTIXbMcPt4gZZ+OV7rEiPaIokpMQWqzkcqYDRQbOLamVwLJ+OogCmgVOGKAOw/mS/OkCdRyp
# DATA 4FWge7KSGzOTeV50Ie+a6aOlZgmHnO9DzEg55sYRMCwQRiK49sR9c1tBb6xdLz0G3995DCaDndMtoq4belPW3k4fLFfGX61tI80K
# DATA VCNE0wwyRuEkSmfMfe29yyNmwFGCcZAcgVYazIzTVOvUn8SJjK/SV2RwHQaQSEZY4Er65fpSPfvD6vd3HlaV7yJ8BXp9FDVQjmoQ
# DATA aAVr0yVl3RvDZazBouBQRFv4dBzIcdCUSt86Opoi1CMTUY0wEVhhanCAzmSWMF89jbrSzJyPq+h7OxTsuRha37zQ0Kpp3QFMBklw
# DATA gg7CuxPG0dBaqFbBNX2HQg9hgG2hVDmgvRe8Y+MZzGi4sTTk6S/mFY9DfmYtW20P6CfBDHXOR0L1fgodIXuydt1awku16M0KeD9R
# DATA hPbFjylmEpj9kLx91E/zEphfnn1++sXpH0+/Ovslff4Z9CwhW/lH+vMz6Fiefa4vrpPF/Ob0D/T/L0+/PvsHlrs8+zsWxfyjSGJy
# DATA 0r+jK79k/cyvWTnTO/vF2d9DQPPsF6yOSWmf/uHsHymJX9DfX9M7KQXc9DP64ff0M93zr/SSr07/dPYrJ5P5XARKsS0Nw5UaFpXl
# DATA cdLpgcSi2IX1aHpQ4u9H2OyOKGofknVKqOU44MhVYKYIJuYaeIjC9UcV762HszHgCw2maCzkWgGajB14q37mG2PyX9ITkT+noGnH
# DATA UPWYcdMKmiuNcn0ammyU5i5sLeQ1dRUBXFHcJNOOYnP7ff7qgbRrMQZJ2FUKaEapZAXRQ9nZGOLMbwD9oGU4d+qZu7TdNShn8iop
# DATA r5ZHE0x1kZoxADU8zUM+otaHHfOxfu+9MEgXavmWamwBUShWV0DL0VhpYs8p6wx582gcqpB1wvFyAkiDxXhVTnM3k9yMdIp97Wkp
# DATA au5WDiep6XDBdeACrbV5GTjwUiyn3hgUuHoksBMQuBAOuDkYIHZZqAVbbvNZ61PXocNZKD4XGmFq1i40mSmKb2qG4qxyjhHEGCs9
# DATA TvsgDdcWLz0b5r9MgE+/DZUhsRwtX5k+COd9xL13lePMPL6FGChzaeb+J4ITBtiXB9YoMNRQfj1JkU/W5PAAL3xT3uJBWcXx0c/T
# DATA lPeRebyHS7CIDiqSV0JxJR6l1Dp5owSHrQKzjOakN530ppPevBbpzZ18zU5ToIuA5pucAlxmBnBVEwAnvemkN530ppPedNKbTnrT
# DATA SW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPedNKbTnrTSW866U0nvemkN530ppPefGakN+vNxqDlX1Z6szVsDzvP
# DATA kfRmYfF5J/FNSj0it+j1hWasy3XZX4q6YTerWL8hPFT8i9/K6xd2B8Ows1rL0AT066Oa3/ys3PGaNc+vebVql//Um+VOwyN8XO7W
# DATA y81yu1uu+S3P75bbvldr05d6vjFanU6zG8o78nn2G36WZ3pflueWn2VZlEUtw2jWW+GqlGW769Wa7VGnMy7XqpS99mddymyrXvbp
# DATA h1anXKt1yu1ys1muNboFa6mF/bBW0DzstYJh4K/TPGysK0pDct9XOW5bIowNqyh5Gx90+v3eGkXGWser+53POq1yg0pS73pVKlPH
# DATA q/nVz8rUFvUGlbDmFaQVg7DdaK3NW7PTzvJGCVvV3LUso5pXi6w1+o3WJZQauetppUbpxZZSI+Wl391FqTF3BUqNftgJB5ZSY9Aa
# DATA tAeZUmN74A8CS6mx1ux36teu1Ii97eVtkIYcrhXjEmxsHtJIxhYlRCmHtcKMuNH5tod/CWp4DDeyJLS/tZYY5VeGkztG/X0rf2vn
# DATA EpwiCIXtmH8Vd/McREPTQwuA50Khqt0vJqwo4a9MFLJQJ02qE/q3Lv/mVqsaTSMb2W5+e63Co4BFKrPM+bLlUmsBa72E40apxnON
# DATA QePJ9VYgleLbzbdzOoWm4VlsYTLkdCCdDqTTgXQ6kE4H0ulAOh1IpwPpdCCdDqTTgXQ6kE4Hchigc9+plUVPUTYdQ/yR0IyWfLyv
# DATA z7ufhCqeyXKPe0ouEhfwhCQFU30bG/32aizJ2J+I9mMuETVXtVKRK+cnIySyIE9Wx+nlqL03i8J+qE8j4owc4oc9tEdeBzI7eeNO
# DATA h7vT4TufDi8e0XIHxd1B8e2828/MAfL70UPpQiXyT9MllvwjOWRpC9+YI48WaSq6zFgOdeLZB6unnnEUlEdedXZ6iFTkZGYajMML
# DATA 0mcbVksJPXIXp5vjCUKj9jlvx5y9C3M27yhhU8SHzfdhvMRtP6K/WzizySnORf7wA/n4PPBlmzq4IEnk65tJIlVtCkHk6zjFOcSx
# DATA bjiljA8Sm2U8Qu5kKjgPjtP50GWlKc8SBJ7jaCgnmOM5q0Ck7JoQgkIy3jAkOxoDENGEJZaDx1wSrYjyJNyZl62SN3askrc0Jyj5
# DATA ZF0hrwdj8AowVy9nlzoTXzBnrmUJh2lFvSGiy/Q0aooXSHheB805cs34Q12Q0F8kJ/OR2PQqKkb3gwvWy48214v0KGUpiwEjk8xG
# DATA pkFCc1JvSnNaD+MMC4OCuhULEqAZyMR/gGjYpMKpKJSBkCBlHRH6PMN4f7zU4OYp2sh/3dFGPogXzGHxk8VRVh+abXqm2afjyRCb
# DATA RiDTQIPADNMrdAhWM1IyRgOCGuTM+lRx41G8wIm3ivcRJgTMrcBMCYLrjsbBTw1RxxOyz2ZD4QXr54Mt3LN6UJUaovm1N9OXpIY+
# DATA SOJj2ACVmWY3R6GRjuVNcmQ0waIPFo57U28xRXH1CAOCYBZEhSzTGMz7oIrmxeWn2G8+3LHfsFEr5hZLspYZGSbxAuzjCzBVjAU8
# DATA JHxGFvF+qGINBnpkAdNyJEMpwzKbiDcQc6HxulgfN0tl+7IwNGQw203C3SR850m4m3G/4DPujZPpZ5qyjfexmB0tosrKu1ru3qYO
# DATA XWxhvf8SxTXb6jqyldLaHCoXgjF/K9KfreyLFIPpx9g5JC9bTvs6J+qk8d0frGyr1JP8VXY56zH+wqXJ+fdxTtkL4hOs9cKMYwMy
# DATA T5rA6/hC9hAfnWZ384zy1j1PdE47Ett6ZkuVmG8OOJgNVFuA2n/+5p80jOBXjnyhshME6c3D8ZinLkpoQhi9vgf8mXpHgrKCOatF
# DATA DMDCRjOW0WLS080VeMloOR9NFJplwMpzg6NIfhbkx2RkmDaD1Mzi/PJ4zyNIuhQ1colqKwkzwjnDBqhXoEVmKJOuOAmSFU7dfIOy
# DATA qJEBjqxY9RLSalnJONTmUNvOqG3F3tzaiVs7uQRi2wgOr5N8lwWahopHn8ncUde8EJ/j4H36hPDbgADO+Xn2WsvK0olgRcaWg9y1
# DATA 3JqGLPXT5bdp/OWz33zF2+tPzhO614+a4cxcMCsMckCkKBlfywvd25Lx1Upt8/qL2lBgZ1Yu7ZJb87DJbnbF5Ld7ldlVGy/o9/c0
# DATA /+88nudMYu/b52XbJGKynV05p5qrVr7rW7Ot4KtZMJNdqbzKJSYf8hYP0xVSSyIKFnb3tpwJVnlW25PtoFp2ScafSKSqZuS7FYi9
# DATA JUk8ofiTYCuW0sqGAJuV+oep2V+CzmfA7XsSTDVMzSw5fDKKxmE2TkRgq51jr07ClLdmpYN6c5iRNzM9sFrhBMSVjSuy9Y2gbsEE
# DATA 9E4rb6Ck+sxooLmDMaRaYw+VajGh+7E9OEuH+aT7wRTcwTMqQIRzikEy44VejhxDihzhypNRKAA+G7hQMhBN87jGC1sEOiqeErND
# DATA CQ3RdLqY0dCj+IPz5NK3uN5fFvRsiXDxHJ3nELYO129Yg+vLs5+L3hWUs745/VclzQVxLmhxfbGqwPUvdNtXEOgSaa3Tf7PSoU8s
# DATA sPUHukeLbP3p7Fen/9uodJ1+QTd+xe/63dl/Y4UunHTwTn97+uXpv5HRBGMnuPVc4H8G99bWDUgFJjHkXScYJ9jeDI5hpdYU9OQ0
# DATA JDF7H42MU2H9PmHecFm60LTbJaUbeoTOPgp6GKdkti5s2GwzIDvvhZghbBPb+pjuMhlyUls56J+NDDettlVolevT2hK1b6P/xFuy
# DATA rbdad/4kpebWN+YN7ColtgIRttLiCmqBUArj5LXOaa4rl9b6ICDQiZ8p181qqVqtstegCqAhquJ9QA7EoB5WsOBJ1yiYYS1Y7/yf
# DATA B71DZFLkqFMjQoHmCh+SI8DZgqKG1rnmthmm5DvP0xLPOrcATjfLuferdu9aM+viXv3lCObdoEe/aoe+kz/f2Z3fiDcXa8wV3Y7R
# DATA PUt96Do0snIFZ4mfVGm228WkSXeQqkWzARbNekDmAXYSl6igESR9qNNEVIRxBC2p6UC/dhhEY8Qr+wG0ilhbKF8seNvAVPSEHJxe
# DATA YI6m6QxFQoiUesiuallZyswZkMr7KP+s0sRb0Udkcwiv0EU+U86nzTm+McUKH89hF6wQNQskABsPWDJLYEFqzopTie4vCbw9RKQs
# DATA GgTqJHsowDBMsQ8xSkdYxwwQ1eiL7grKFQ2xAbE/CieBxzvfWYVrxr7ISWk5KS0npXWNUlrn+qCdpjo7wuebmwVcZhJwBXMAJ53l
# DATA pLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznLSWU46y0lnOeksJ53lpLOcdJaTznpmpLP8
# DATA RqPavLR0VmPYHrafI+ms3KrzTsJZXLGcly5XnEgzVWs5OopWrZOv8Hq3u7nGq/VuY1XIqeuzJJVKyhKXalc73W5vnbhUXRLpRwlT
# DATA UKmXtSxtqTrnkw/MdfJqUoNuvd1a93yzudPz3V631Vv3fKexy/OdsNcOasVKmPiNuuf7rTIZdrPL5u1P6rVmuebXPL5WlmvlWq1e
# DATA rjXa5Xbbq3VqdtK8YbQgz9UZdAbddTXIcmEFy293vUa9RgaPV3vVUbdaSM7U3Upy3UtIYHEX0hJY0hstCax6q9Vr+5eRwKqG3TCw
# DATA JLB8SqidSWD5g+qgkUlg+Z1WrdW9fgksmgmV6fedJu2+T74yH7fKeRrxeDpFjw/IGd0njeEU+NQF1gkkOrSyLhFvMX5UCJlYPmDl
# DATA 7qAA+w0U7ygonj2gvXZxHrhuzqejhB2OEsrqIOKEaxbbWvlC5BcCZI7o2RMfBeSyJ4wbXLNiV5ThWhvx0YaajzBsEu0ywWOVHcSN
# DATA rekXfz+nnvIvaqE4HFfMbT3Z/Lzx0+e8ZsMUbrOslzHwneS4thnv5ml9wZjX2eRifO7kkrPgdL6czpfT+XI6X07ny+l8OZ0vp/Pl
# DATA dL6czpfT+XI6Xy+ZzhdsQZ2QDweHturXHEumXBEo3R2x9XiR9EMYCFvVYTRkkKk65t1mFYBnPoJYwVtJEiOPbyrkhe5FkIfG6ORI
# DATA xmTz2jsFMG3NCRjCljC5KIn6F7Y1cjvsi+aYSYS+01DxySuMawSee29nR/8JRy/TNWPB/uFjxuiPstxgq+UwmlJ1KFUzphFVvA/H
# DATA VvJvYPCh7oqQagnnGCeBnKHiVsdbe9ijTPNLfpGVP0WoS0MNTkK9Hxt86p3gzKJCn/QbZ5DMmmsfp3bK+kf65bVtuIPbkNonK9ed
# DATA rGT7j3KZETIqkwdN0qjehNOAyIeg/sPHBsx/8opJvIK80VvNhVdprIIKG12j3p4dg7wlN+ra4LNHxfKq4hpj29pfuJzrGm+3ZGgy
# DATA h9dTQoyXpc72BEP358mYpnx/+7fyFZsB6ev+d74j3+lRqtNPXnmLJR5e2X+0AXkr0E1DYTq/z4h9TxrVUdw7NoVLsSk4FoUXm0Xh
# DATA ouz2T5VdwQRgpURC1mcxuc8DmNvd9zUNN5eUD7IuQG0ZbS7Im/rsfsY8ILnEQ9sevM/9lrd5YVFo41O56hCwYPW97KlbyKnmIeSj
# DATA sRsJ7o0Sk6JCoF69ndz+mSObeA4OV/N/r1g5IU+KcdW6CUWukbWqCRdlyfo4iRR0i6as1UjYDWDGsGQZHhBmLkuBgE9AZDZZCIfD
# DATA kuPUJUOgL8aojIcNBV4yFUZ7i9MDHAcBI/p4OGdxpSTkMDorcCnBLQb6Hi8MMt/4NHzIMV7FrHGujtGLcU7epODAnQN3O4G7AlOO
# DATA 48xynFkXQHUboeN1cWm9I4RNZNhqLq+CCGzmmbLPTTM23gTJvYos6MrVRb+td2JoxnF9G1jTJVKGyxwsyxGsU0WOxxzRZgEErBWz
# DATA d/sOQkyHGNPk04G6oBC1fCvJHw6Lq9t+XCv5pfqn5BR1jjZQyqugGr3rHf7EJpuXIDa3mLE1e2hFAdhnyYaT2OOtJFuEhxsCvKF7
# DATA WLhzRSh4I5m8iWFlpvP88shjyiP0UgojraM4WxiCs5n0mpKiMPuvwXFwX4ZYxWYGhRUdBkU3UfXAfG8n0zwXmrBmBRBpsUNyih+L
# DATA HCZIz0QiabxUgVDT3cFwJQRc9PQJTnex62TOKSv8V/FMc8EjEkZe9OcLpcI0jia4yBuNQFgFkjhWuwB3V6qzUjCEbCpiw+RsaiGt
# DATA lQ+dYm6pV/hN6FDN+YzlnE87/2Ig1MzNOIjqIOpOENXGIg6gOoC6FXg+bbLX93OdZApHN48mmSjTfVkmZQLUkqUCKKXz3tI0iCBY
# DATA xPEdri76HV1lELOvBi8ns4UGR5QvbDmbLg0f5I4MrpxdkxtRgiIrAKGjAALqrNTvQ+a3xOCxJlqnThyvQaqyRwEGxp+UOpBCMvrH
# DATA DFyZK0w9Acn5kNNRuZM9N2ZY2qxVZDY+sOiPfM7jSusOMyTaT61ARuwcgHfEwCj3RdsQJnqkjiVvvsvisRUZR/N1S8phGh1x2d/k
# DATA T1uwa14bXHYS2IBFqZlvgo25NsbuaumslxBg17VxQQH2R483K7BLxYoCOyZxodZIV0H7pVZi/whbRqnkySKV7V5sgVPmTlVEupgD
# DATA QZlTr0BH2IQRYAOF11sQ0FWMqVG/4r0ZMcHqgol2vUmU8uxR9rpguxKriPImELnGvZVXhkWJARJE9LpE6bM9sbR9wYIuWMH/+Q9/
# DATA 2FzDOWuUimZK1yQU4l/EVaN+NDeS9/xLpr7E3LcEqoVLNZ7pU/dzsraEeXxxeHUeCT6/N+RD4TQ3mPSiowV0H1Xot6SHO5GKEvXH
# DATA gMA+U/hGA/5NJuxXUaOXtNVJuputvh9MxBRAZZ1VnVgLpjhgsJV9vsJqC57qcTiHJJbsbjJPeyzjgdGLhT6WkJYVta4pmAHRIQj9
# DATA UXZo9KSmUBsUTAd5+ub31xcyPtE649xTKT5bhItQ19+7mMFh0kYT6IyJ+SSIOJjDF9Rx8xAC0G9Kh+Q1CTGcNDNUThhVP8TRAq5P
# DATA qsApQkic0FyegkxvCBVFcpVotCsxPTO0X7Ai39lie8pJSB0WVyi9eRIck988oTLoyvxQHSUYKYLsQMwyIQwTDlIFCmiUm85ZOA5p
# DATA AZfI/IQ68tSMDGpUndCokfJcMgLFo7WsmonLzSNF5x7S/FezcAP7PdV6/WjXev2IFfis5Sqcb8x6t1oOS8Ij7AeXAyJUkFS5DHib
# DATA jL3eUJ6nHKvIkGE4HHIN2+NA0EuZvJpmaBzekXuUOWM0FdQXYbD9iexmLVRoHiTInkUbJJgrUj2Ea/XuQj2x42CL2vVHA1F/FIM/
# DATA K0C8lFpSN8RLsfBmy+hRS4S2gt4/n35z9nenX57+79M/nf0aundnP4MkHv33m9Pfnv1KpPF+d/rF2eenX+Hv6Z9Ovzr79aqinp0O
# DATA a+X9jNX48Ow3Z7/EU6df00XW2xPpPfr7R49u+fLsH+i5P5/9HHJ6yEEvCU/KRnrv67Nf0N9f42dW3Pujk9Z7HqI1Ymm23rxMOR9E
# DATA 6KVT2RYMxYYfmtiMMN8DjhFiGIDph5GCrG/g9wd6O0kS9qOZwlzpAuMR9/ZJzGT9W5X03pB8WR3IienZURrUzk3r6K22yfVJ6Ynp
# DATA ZCuJH4opCeVJ8WaMRNaaY3hyLWrZvKN6pg5dUFXIhBFvm4TThdPT26HNrlxST2A9j+U89CDKLHGzHgEIPboJnudh7KNsWCJzjU+U
# DATA qI9WOGeeNZH+5UMHaLRoMsEZHYgJUWMbMeIL2d8WGeBip3paEnvnF8Jp7Dk//4R+XkvqXcq9vyQLMDfi2q/Bs+/k2C/i12/GrYtJ
# DATA FmvAktZ7ml3nOpT0ikXViyISUg2YbrLgEVPbJSL/Kz6xJKJYsjgra6zCZHEczuMZPxOmfKA9Jrg0H8WDdBeZvA9Rh7KMVcwRVS8i
# DATA BLxxl4o/ibDBJCZUhj1b4ugzc6F3BukigTBYwASjVMkczy/psH0Sov9wiZbcMsKDI0qACKywUp02hjQYi9xXH8FqrWfm1PCcGp5T
# DATA w7tGNbxdvMdOc5Vdwe6N4vbLwParQO1OFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK51TxnCqeU8VzqnhOFc+p4jlVPKeK
# DATA 51TxnCqeU8VzqnhOFc+p4jlVPKeK98yo4jVbfq/evqwq3nDYDQfPkSpeceV5J2G8nOpbvWupxtWrdaP6Vmu387pxw36nq+qGMhiR
# DATA ZzVJ1LMkGo1q1ja+qO3J4Sm/m0uv3fD79f5KQ/nNmuf7/shvV49rjcZn5ZbXrZVr9abX9elPtdzBl3LXX9Nyq9J8TZ9Sa1ZHjdZn
# DATA 7bbXrpUbZAe1xjmqcyaxFZk4v722AjqWch9l3jLOejOrgHruvd9q9P1WvbqS5Xqr6tWatc/KVNYGWUu5XZs0G5T3z8p+V1+5dAFq
# DATA /iWE7rhXaKE76WCW0F27Ua83GjsI3Q2GrbzQXTDo9huZ0F271ey2mkbobtDuV3uW0F27Vq812jcgdIcuVd6ONzx2L9atRX2474U0
# DATA CkRBSRIuLOatSMXVecEsWy7LJ61wy0qQStfQSiCyEO+301oXgb+QU/U49lZl4KSeUUtga4tuwqqrmTSwPC8hp9IW6br1WwWKinar
# DATA Mmtra8Y4Pr36Vd2mBreDFVwXFHHSbk7azUm7OWk3J+3mpN2ctJuTdnPSbk7azUm7OWm3l0zazRZzk2Lzga07IqQ2wCm3V/a/K994
# DATA yZFluZTkWTwPxnI/etSr7wXzUeX/Z+9tm9w4rnxPv9anqJkJB7tNAEQBKDyIaupStJ5mJJmXpK29a2kdBaDQKBFAQSigm21ZEbJ9
# DATA 585MjGMdsTsRG3Hj7k5s7Ebsm32hsUfXsmxpXuwX6P4K80n2/M/JzMrCUwP9TDJlkwQKVVn5nCdPZv5/PJPc4Yu7tykHcByV3qOc
# DATA aGNozMzGfPtO7h135Bv9mHIvMk3ewna8Hd8O5UM5TGYFMv/OuWD42YUjZ5ogJlNAc6TDHaJ2h6iXHaKeO+bjjlO749TbHqdeI3x7
# DATA WcespRWwHQy9dlllNcesr1HI4yqoC111PFvVDHz1dvZ3laStbnYjdmBkAvDqqaxvUt8zZkGexTCMWYAuUNgG9v3LohO2WPBaVMlf
# DATA LXwr4ymkmM2whmLAoWrJ/1Oiq5838TUXTIT9+rIIN60IVzaPLw+qoLRxPDiadOWUSKqHMt1e9T3HgViIoW/FsGlHMB+9lbyHB6pF
# DATA RUY06PnFPTxgK4+HMQZ4YXKiDyS/24PKJvoQPoaf8kCHtpeSWTIusE+TWukAXv/BkQclTVSyGLw8MYrEWy90Lql1fG6cmqEKsUtB
# DATA UIAwc/o6wE4Co0eFpI+DM3+Ca3KUTrHuzlMqlmAaskVsiQDgNDgrMPIyahcnyTxZu7lriwHAZEPvlybDSHdE79Hs5QAzpD4DMLh9
# DATA d7A7WCUI0c76mtMBDS/OwWIHiXWW7HpL1tmtL7jdui0U9trlgXjB3FoIXjT6BjlJQKb+pCy6rfgHbT5GClNkLUP12lWFnhMFjsvA
# DATA pi4oIF00OXWJmtRyeOpmSohz9Q9ZbdMUWET6jQnSqoZ1Vm3PFKR5T4+eCM1SgVNpfirbYhHmWd2jnKRL6GGjxGyo7DNUMPqQRspQ
# DATA QmBSk/IGikInv8U3GKNkXoKb4/yIxV4lyhFlsY7xu2aiFvMckKIqekbTeFJgZXaOjVZlz1loWvHexgewQYqgyArAEYw10X6Ihbn1
# DATA sX4M6IqKNW9Tiro64m9qiasuzW4RG0oC516Bp3wF7wibZUXVCT3GNNmPoGJV8iyjOmFl0aHHoAJFfVkVXf3CxRi/RAI2dp/kLE1n
# DATA aS6zNHPjlPOYOo/paQbq9QtTSgxSpaw4SZIhq9Rxg8jkKQcDaSpLRRJLqp4XxFlRkMEIunNoRlifZioYe1Y8Wb1T7YqXEbejgL3F
# DATA VoJSd5Q2qZYbOUz0fGPGbsIFHA6wgUEEsh0UbBMomFhctmm16k7j52a6i/6y+n6t0sm5qj6vvlvLeObNj5uPEcvyb0uOi/+qX1+N
# DATA ctGFISiXH40i6kzG7Fos4siitgyxvuEH3r69klGplemCciN+GCkCGU1BsFVucFQgux17f9tUL3r4OsV4iZCxhyTFmoec6ki5h4Cx
# DATA dRimfdFS1RY6XRoM0ovg4FxJ/j05TDj/ujROjfO5Vy3nc6/WtHLvMS/UINnc16pMgmIpgM5TlqMUaUy5S/zCgwj4ImzW9dQhXBEq
# DATA vYDcyrXB7TMsWJ1hVoOWPHub+lSK3VsTnsqOZQKT5VtlrtZVG4GVb1OYUrxMxoZTPJpNMeRAtHSQn1jxiMGwHqp5NLtSFDwzCTvA
# DATA jsbBDci7+hZ59wBVYCKyEtn6YC775qpdtVKey74CT6XZRN2XokhpnipKqSD2SWvEfvTuJDzEVl69NMB6s9nSwHnyzO7Dt8yy91fn
# DATA VzYaKIRf8jTU1rXOpLeYUyHcCKD7hF54QDaHMdPJwn1KDW+g0E5dVh0eJl0m+Xl9rAN7j0QomJlWuGKWT8yqTEoDPeU6a/KiRV9E
# DATA ttmD2dY1rbI647KBUTLOOAbyBprOw8e4qrwuI89vUg3r6rwKvWqd9wxRRcW2QHYh0HRJOWLEdmOMPNe1xNufxYrvxdxY5b1hs5G3
# DATA nN9UhNeL4pDIMF69eAqJWZvj9X8ff33yq+Nvj78CY+tr7/hfj393/PXxfz/+itFbXy0Cu/53+ulfjr8DY+vk73GLJ0iu4387/hP9
# DATA 9M3JL0/+sYBwKEwK61v67Y/eyd/hpyLd8TX9/it+09fH39Kbvzr5gvFgQHYpAtiv6OsfKUD6yTG7ngeXSgb1Q5c5tHlA0oekMXyg
# DATA 1CQ1LnAy60xZ/V46FMqwaCrwxQNM/+KhuCCl3cKF2sPpc3AAoFDCT4HDyBtRebtnR2nkJ+FgLcbrTayMd8MjE1PH8bJ9LaqDuGqQ
# DATA 15JSuTySl6qF2ZLRY1UtBzHFc3I0f7/URn3zu7lKepEwL7gMVUxEC1925kc6Xg7otVnRXTjT63GUgQ4yFsQEkFTdZRkqB5ecl6K3
# DATA wV4gkRFmqII5RQzPzxG+lrx34q6eHVPvJtNrcU6plC6QvU6vjKvtmcVWdl1or9NT4dBezhy4eHNA077OZgW8FKstV2UBXIYBsNH4
# DATA v+XwfzWjv1TMhVywoF83rFFdBgdsIfmAmmJtKGXO+/qUFbgGQvWKkzCfznenamsEb4FgkZA4nJg36aA45bLghOJUroONyGBP2NcL
# DATA fxA24KRwvUWTcFBQlhwNaHF3huKLulyMMNYmVEN4DbmbYZ44wtoUMDtGYB5QoOLygHOK2jhcM/GoSFnMIHaPrItpPIq0o4qXzxA6
# DATA lqFhthTEZqEXix1iQFCOEuYoYY4SdnmUsA2HnI3mQJuazlc7DTjLLOAiJgGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGO
# DATA FOZIYY4U5khhjhTmSGGOFOZIYY4U5khhjhTmSGGOFOZIYY4U5khhN4YUVmtXu/zzmUhhjV7Qaz9HpLCFpeeNUGF2vviBV/Wb/aDe
# DATA mqNN1al3bEbLaFPVpuQQl5GUQY0VKYWU5fs5pZ75sqv4duHVc/lv3pkLPWj5lxh6q54FXmvlApdUZYH71boNAcsF3uo12+3efOD1
# DATA oHXhoedAbzVhsQmkzK9noLegmQsgCsKwWV1oFvS45/vNg1owqDQ9v3EKgWx1nWicAUDGjU0DyKTd5gBkQdiqbwAgy10BgCzodnrl
# DATA DEBW7wRRs2wAZJ1ep9KNLABZUOu0WpcOINMNdC18quQHmkKWu9+MjnqBINiENpYPQvPGsn5c59SCI9N6tI1FmSXPbLosUKorC6Ri
# DATA Ox4qpSVrwj4bRLk35zwKYhngOZ6/GG+SH5CdAJNqiUeyYjySkinzyyxLFvqChRdU7uq5FvXefmaXzEW/yfbcMi5aq9XK09Cwyrya
# DATA UpYrt8JcWayxdvI3zvkejPvQYcgchsxhyByGzGHIHIbMYcgchsxhyByGzGHIHIbsJcOQoS5QKN1BVIh4mai7Vy6w050/jcnsjtK9
# DATA n35cgEP1INpjC7aAjvYhftpDlbxrKjSfLoN1NNnZ/Szu7chDu5/poKmFwgQJR52oNCILdbeoXnXXDv4uqzrrgxs7Er3du+gKPrr1
# DATA JDvG1hWc2OfWHAf7CPX7pRRx7GPNe5F+eoqSykoeNDGe7KjeCvrEkn5KwKh7e2+sdu+nP4Bhd5fSh8Bfo992P+On98Z3+UwGxYl+
# DATA /Au+RvFYmppcgk3W3zUZfldqHSb03OizGkZ5/pbSd6a8V0g4ffLHKD97T3BIKn/+ckLRZ4IH5UecSPaJLX/389WvY9JbJ4oHOzuU
# DATA 1CLSvHuHTVtA3lSWUEwoyaZeUEPi1JfYjbv7WVZhrMsSd/s+yjibi5fVIBVL5KrkkBoLdj/LMgxFh+KMKRvj1xQ5jyXdkM749m19
# DATA c2k8I9PkMxXzV+VOnLKj+wocEZpYf4hTd//+xT+pM43A5sW3/V3qYigSC8EX/d01YeN4pB32IxyX5OWPxdA/z+rC56qO8GRSt8nF
# DATA qqweuJur/Xelnu1hBqurnnVDoRKU8y1qMhuJlLAQ+rg6cCujC6+vM3CzNq+emuAM6WlPcfna3YVV87McmOtn1jWJR1BZzdqDShSi
# DATA opNk5oBLosVnUOIBzYdMn6proHlMxordXKQp2MN4RNPFZYFiJY0eiuYyyTFjnM7EGXUmnL7Ei68vsS1J5iboTvDKSs5fvx4n8z4O
# DATA wYPIAfFVfXA63MerpskwmdDMbC1T5iaKVjw/R7gvgzSzqLFx0aiZZSImZ2TNeLklIqnSvMJ2zy9raWDBbBo5MXqZugUCnlJPMpEP
# DATA W+j9KVllBXE9iZY9Im8sb1nNS8aYRQKuJ6yH/mwyZamvWL13TCP/SPQTEiX1YUTs1wh9nKY8+gId0c81HGdCORNqQxNqrn91ol1O
# DATA tMsaflcaXzdBzOuNWQymVl62ykh5vS26UHZTwsgzjhI0tMN+khuhBCGgB7CSdx8iNig61tQJZS6s4GPRU2qO4SDuQfEGottwPoiE
# DATA 1CiKuhozti0/xURUAR+UnDak1QtLlLQcPGUTeMowkaJjvXv1eR0QZcJuNJHAl8+r78ZuH+FmP+BPq+/U5o7iC/Hn5wGdYufelir5
# DATA TRiOq3Xys7LIsSzYq6fF8XlWlI1sGL8myWy/nzWGTxj2zhIeGpc0G5HxyFpU2YZptOeDJGZtqw6bh54+QQ+rccZic2OW74WxSXHY
# DATA j6YXQRk4R/4F2+XfD6P0qcfOdgstAG1cBXcy6WXJOHGFp8wztE2Hw3DwlPJKywdyeLhtNgCmm1GNXjTiMmDxNpyC8LqziRbXpUHq
# DATA YpgWWTPcFs5QWZ9vWauWfHuDxnjZ98dMnVlsap+yrajORdFKIUOsHo3AspC8ZGk6WUxIFb0rSqcl728YiBF1+qP401lkFBSpktKE
# DATA DqyEaR/Tjn7INRH5OlUV9wJyM+umts3LU+qg7vUkJz+kusMqiFqq2WBITSZRGrkKsYWqUKMGCU8WbucppCDnTFmVeyHLLirk3yBS
# DATA k0zOdqUhZ0S9e/lh+LpacH27FvxGOGA7Qk0VIptFA+OAMySdjTEBowSGk/aRmht0RGdRdjqXPF6pQe6yHPlEsd0o13pRBBFFTLXI
# DATA oojScdSJmQgr6peTI9YzNJPwUXR4ETloj33bVsDy+izMhlIFW0HlmpiLmoJL064hd23o7BWpx0zDOiGoPJRRh2Rgw1THDgqvTxYh
# DATA 6heyjFVAWfiQKjV0IA+wVUztsbmxUJUXyLWRBeH8Gs6vsaFfI1/TnFvDuTXOuCa00gVyaRrlqsrm6K8wxamaG+/GtbMy1nk3mMm4
# DATA kmPPG715mQO7v9XJRX3NTHp5V4M9cporetbLuZSdj8TOEPqW9HpiGoRdsQtyDgne1UI/s41kep0dtT1lV/lFdAsf8YZ+vEIipZ42
# DATA PaP+bub5VTm+iWFgQsY9GS985g4Xh+EzuaMs5+SiMR/NW+074U0ynBKrTDeOqnraRFV/N1GtnBpVv7lxVGXbDyLLn06Lm749i525
# DATA YuJXWxY934peZU3s1Kqg8WfJuQCe/oG3d4f3KQ7JxJYb2fyYDO+9JtIKWRbiWIhdB7NLuTo3psF9Ksdx70gQWUU2vhmrfZhLKxw4
# DATA YhLRZLBrmdo5hf//RLZpR09QaWLewyhpQDoyZTgMaXgHbGdMj5KBhhmYogJls1gNpFR0QjXZEkqq2ftrIS0xJCeDIsMseccWvaUL
# DATA HmYiNFF4UQpeN/75z2MMKexeGc1SCPKnR2T7JsM086LaMetHg/EpC8dzpZotHtt+1WwZWPJf9mzR4w/xISvxMwUmW7mkUUZTq/qI
# DATA Dcsl9nJY5RbrcDYhm5hMOpt2+N8YXvgVaIN5BuHJb/D3Iu3wvx5/yTzCPx1/d/x77+Q/n/z6+Nvjb07+Cz35HX1S3EJmHIJYKIFz
# DATA yB4DEb8ERvHkC7rhdyf/QA99g9u+O/5XCkc/+fvj74BL/JoxiBSkYx4+DzMMU72yiQVXeBBPkKP0TEH5K7nD0UgMFk4ydGeJMFlE
# DATA D6kUhUYAw8oQPKgn1UbPOI46NBtfBzd8pLcx0ADAaDWHNrQmE7rArhpuuFAql4c2VHVE3wbOhibu8C8L92P7itXhPk56ak/LhaMN
# DATA OQI5sGGccmV3WMPNiu3CsYZvPhsP0MuE2hkyTLqzQQjyejJlzZ6S9yH6fu67sn1evPiFjfH0rNn/RHGYDbmnTGUbFFwoyTTUa1nh
# DATA SNAxC0DD06vgaqtlvmVdF87w9DQ4nKEb6c8x0mtu4VkG+JfDU3hlg/vFj+0bDe1bjuxXM7BLtZzLA4tZeF0t5zLghHOpxAoASECK
# DATA 8xd3rMTqc47zCQrFpamgcqCt6U3UKYqHN1/LtmIt0Q0racRe0fl825BIaLysWezSadLhFUcejzUqjvlxXEu6NNcepSb60WySeOGQ
# DATA 8W885EdkNsSdGEvjOZsgZwFEz3CwGIF3I3ij1I5qtVZI1gMV5/tRmCJCbNt1pnDFiJHIXh2h1Mnauirq9uxI6pejFTpaoaMVXhat
# DATA cMOhZqOpzaaW8VXa+Gcx8S/CwnesQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0rELHKnSsQscqdKxCxyp0
# DATA rELHKnSsQscqdKxCxyq8MazCwK/Vgs4ZWYVRt+dHjeeIVTi38Lw1qTDwvapfPii2Wp/6jWK14TUC+rtfDSqf1lpexatXvGrjoNXK
# DATA 5VLHb1c7vXmMHYVVX4qxqy2QDeWknwD8WnmAX1D15wh+tWZW1nJsLSP4Rc0o7CyCEy0+YDPIBV+ptvLBt6orQzfJzIVeKwdrQg/O
# DATA FLpdIk3fq9UaB7XWkLrWYq11UGttnNP+Ioyw4XuB3+jXg2AulE7Qabc7S1GU22MHpd1o7KA0QQs7WO8GzUb3VOxg2Gv36jnsYJf+
# DATA 7lYs7GC3HjQCgx1sdzq1ds3CDlaCWrN66dhBs00Nwv/7G83X13D7xL71FuwibY7Pvc0MlGrq9XZE3U0cFiR+SwGGgVqJqyzQ+rCw
# DATA uPCCObe7bTTqAsnPu8nc83zYAV5d/thhsnW6cQ4F2nRCpoiRmw/qXjhvqFjYwHxk7c0FekRXy17lZd5eWUzJJ60C3yf/pf7YM+71
# DATA xMG5bC3M58kas2VtktmecMBBBxx0wEEHHHTAQQccdMBBBxx0wEEHHHTAQQccfMmAgzbfTZItXgwhpfFRcUR/9wfN8u1KuUAzS/XT
# DATA IRfhrkzZNObrTTkkwwfd0Mhu86/g0nWGCDjy/r//zWuV8a0bRePSR/TfCLQ1CvfeXvn1j259yFrqfI6OF2oQCP0oQZR4ykMRlrDM
# DATA 4RvExWsf4V6m44XtFCHumqfwid/1rn2UTVLnRekUfuToVe/ff/X/IjILad+pVsq35SqLe6JrQJAaZeYQYu5s92lnu92Z7hf9TPe2
# DATA pLCbcNZ7zsW2HhP2HpqGeaLkvY9qb2u7LIWDXevp8OfnaORlUMDmD7NfNANsURLgrASwvL9Wn9V/j6ldUhHkNb3I6Nr8EK7H0Osm
# DATA 9EN6yGe0H8IJiarFUkD9MJ6UvMfxlN1PWvBdKqAIl8/GcjxZFW7u+H6YSRmNIdqY9PgsciaaM6dws1DOTyOYyqGR24FNdPVKN9d0
# DATA CtZqQc4YcsbQvDG00KM60RsnenOaGXUzxHAeSn1lokU3MfiLT5K2UcR5ZLQbqBnG+yNF/lIaagofOaFhoQNxix5uFiWJNAR+Fe5R
# DATA jcfhDfks3yE6NHBDDmztliWaKRuDv55AdQb+sUzJxubBsO9CVDsc7msz3BclBfokKulTbjWrYV/sdhRZaP64+l7enss9yxP+9DzA
# DATA u6y82JK78ngNP0nnqhBXHqBVUOmKbSXAlSeHiYg1JTMIxoSQYxHIyhAtRUskooaH7IUSWSYxD2lcO4AX+eeQZ5kM8+pFolJEtl+S
# DATA jXchBGGodoSiUd9jQ1mfOZVGo2YHy4WdFwWgzcKb2CRZAk2OaSkHjA1YUOaMoQcsQejz8a/OXHKPNi65R3LAXKx0XXTvwRZBRxgy
# DATA G4CKY1+pf6dM+orGrI6jWEJ5dBiKjyV9RO2bikAmqfc1nxEeQ7UvinvTQTRVYIGJiks6TqbnL7Jcyq6uzLLeZMsy+9E6Wpnql6TM
# DATA fgQBIuRjO6EI2YAolibS6yha0GxfGFmUu9SJ42LSI2vE8LR60aFoTunBbSqS8LhTFne4pA+Z/sbMFdPouPTbs/To/KWVT9NzUFwf
# DATA bFxcH4QAt/NiBvX1GY8q7YuWvmkM1Ovtwx/+NDoSa78dQkHL6ydDaViYHIw4NNaoG3lUUBPQwoDKAa+KHfC9+Jng4xiakBXmvPDb
# DATA +Qstn7IrK7RsFN6yzJ6sLjM9nqteUZQDcS0rL/FHYB8+hgFqQqmwAgfiiGF55I4aJ9gb593n8u0xvos6IYiQYdwTyxPHprzxjA/P
# DATA sXjCCGiXC+j3srjf/BKpbFoiH0RKuQ7Dx1T9pAiXcj4o0gOMNCexNkSoL/H4eBdawJEIEgoYULUa7t94Zo0AYHbzUBan2khB6Yr+
# DATA 3QW0mcWEnKmYrpYwdy6MycvgZ7OCcI4252ibd7TZVcr52JyP7YyLjSt9cpckOC1TcpnpYQRE5YaNaVxs1wg1uCTyXM6TpfeewN7n
# DATA TdZYfmryvhmeCavfTwGdZaGY7sq6lFHjTkOd1TfksB1qb5kBd/G8QO3a2+kMTwXcSQAZ4E59twB3S7FxvlzW4LjyxpA72c0DdyE+
# DATA CGNMKMhQKea8mnMgqgcy76EOYcFn1ygz9gvb2r1DLGTy/qJGebWXz/f5kSfRM/REXesp+mXNYzV+7B26+8h+plZe4yZciajTpil2
# DATA 05KlNn1+IXW26+6wT6F4n5DlOYqOSrbks9J1lk4ADqHDxPO5pYUTBYvTG9bGNE1SpjtWnamzoDhhesUDNwVt3PHi0OC+RTz2yt2v
# DATA 1bX5xWrbmceASyqwaqXM9c5q4dRHzTT8Uu3J7eRrKvSmlQw7haJV2Atk4T+Trm9EcRzIVJFVs8ezCUDvsrCdpKyfaglkbwCRe0GM
# DATA 5wwhR71I1JmEvamFkHtfXyue/O3xdye/PPkVIHLHv19Ex/3zUvwbffmKnvr1yRcnv8Rlj/75ii7+jv/+EuA4uvLN8Zcnf2eQcF8f
# DATA f6UU0qHwNYZ2Kg3ZDhN34019tsxDz9QZ76/Dg9B7sxvLWSwRvVf7Snj225vE0ahLHQh/O0wmg66x/uH5no3FdwpXgrjOBkdM103g
# DATA 0haKKDsNsgUK1fPgqegZNbTuWoTcGxDQYK0Jj/8WnoTjyGUzAtMpXDVHbnnRXB5Mrk/RYXJBBqfm+qqvnwaTexCKJPhlAOV48xXZ
# DATA jvQvjQniusJojgbjgHKbFd2FA+Ukz0I2c0bo3GReZaZT2rBRk6mhdFBkueiKwgt8NLyh32Vre38WUqOYRtS3/TBOnxZg/dDTDx7+
# DATA 2EvHkSJl4Pg7pU2pwszYBoJrcboBbW55HV1t4ixtgzcFO7c8MQ4956yHS7IeNJbuzEbDS+FCvDqD4ZLshY3MhS2thaszFqSSLssM
# DATA YyjczIZ2GRQ7KxsAmsMicTcag0NFpowZqE0O8Wx+RbZ0kuFwhu4aC3jvYgbRYYcFS4qklC+dyB7xJxE7KMT7hwxL1WZ7GumpyPh6
# DATA L57wKdo03ZhwB5BWqnyzGiZGGXJAFuFE/Bzq1x7NlWM+4MA7gt5PPqERzePkdSgDk9605D3S8ZYDCgoWNu8EXrBb5KyARpAZTQsm
# DATA mSE/oIsD6eA+ZXLcEe8xp30k7hreyxmNmKODE/JoXQCRqSpBueqYd45555h3l8i823D0OtPBrnVm+ZXPNC7Co3rWeYYD4DkAngPg
# DATA OQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQCeA+A5AJ4D4DkAngPgOQDejQHgVfxqt1o5OwCv
# DATA +lwB8JatQG9EwbN4cZUMRyen0bJ8b8wplAbNXHbVglYjiObIapUKFUBtDVnNenXrzK9uVtqVevXsr67Uz/zqarPRrnXP/upq9cyv
# DATA rlda1Vrj7K+ula+trGuNayvroHZtZV33r62sc+261bzKDM+16+1efd4Mz7Xr7V593gzPtevtXn3uxlW+trLOteurLetcu77ass61
# DATA 66sta7tdV4L6VWa43a63fPV5M9xu11u++rwZbrfrLV997sZVvrayttv1FZe13a6vuKztdn3FZW2366pfu1JToXXmV583w+12veWr
# DATA z5vhdrve8tXnblzlaytru11fcVnb7fqKy9pu11dS1rbroVL2qo1KP6iXDxrBO/Q173RotOtBrbP0sVqtwY9V64uP1eDoaGxjjqkJ
# DATA iAWX9+u5IP1mtVpZjElQDrxKEPQr5WE18Mr9SnkuN9pBFLQbS5HszTPR1KsZTV38ORZNvVkOo6Cep6n7rapfCXI09Tm+Omjq7ajV
# DATA 6WU09aBSr9fahqYettq9sJzR1Gt+0KmUL52mzs7gYps36RtPpyy2ayx65m1tisPafmYeiG6W4pYtu+mNGg3eoIntmcxEX9ztWIef
# DATA VV7DB8E225ZRt7ZlrAS6W6GuZ61LcSmnZWCWXXSN4GMJ/bCbHL7aoh/xp+ypUvy8RK8awgW2Ygm2shDc+jzMAvTUVlO9f02Wrcyv
# DATA 4yW7D9Rar65hZhlA7QXNPN2FuRMF+eXt8mrYul1Sa9zhy+oaO7nZr+6g6g6q7qDqDqruoOoOqu6g6g6q7qDqDqruoOoOqv6SQdUz
# DATA i1FpN+zsGvuOUu09Eu2PTPjjrhCruMtmW3lwxLhyERUpDpNutCfoCroo22zRqLNrIjJRhA2yVwmCesBXMcsT2bR0T7PReWqsEOfq
# DATA NzRKDUhHxOCCmEKYba8pgcdDBRvJfqnLC5JpFyFzYeILqjm3jVJKQ3W0Uy7Ua7swjnBQZefOTz9S/72691d/gX8nHMzHd/YLVK4W
# DATA p53L1luE00NVYO+zg3AUDwbhq5XCeDCjaX/6arUAybhXg89/ylHhaayJy8caT/94tr8fpTIusgCZ9+j++68abHwnigc7eMPt+ez5
# DATA QclvMk3+7fgNgda/wfI/mQ7vXCgSgAjg0CQfQWh+/DgWqLxfqugg0TkrlghGBRG8gKaeCB3yC1WdgSbeFPJ8UzKXdQ0SJSFItigg
# DATA PWdCpiFLV19fZ05xBse9FZbsZ2aiAYm0OXlaejqr5Lt3MbLAcTWnkQOxD5UAKLnYkjccYxkI/rKQF+hwOnVOp24bnbo5MRenWOcU
# DATA 65Zo/qxmWdwUJTtvPEE7ZQ2tfJyMlN39vKTb/gzSuBBmWqXdpsAWI/Bm406sgsb8jtVYtVgV02jnJenyaK0FOTpzX79y7yGGJupa
# DATA dMTFG67lpn4i47ZSTMvIV7CBEybUAwMI1A2WcYqsoj9lgXoJLoWWrydjvp7q3oVYLLSmlNocEFue9STjPKFsRXGOoI1PSYlhXGsO
# DATA IR/5S3ocnegZIGoi64WeyjxMI9UqpT5O9w+VXcRye5nSrRoadfofG0PK04YUFOuA9xGlYpoPC/VE5VDMOhYl7ycYORce6fRn0C3W
# DATA +mPKXCl5PGnIDbSCBxYAqnhqCzmqcGZRkHEJhT7pudHHMmYlRoQZVEyvMmcJ0nU5cl918ZIjqlfnxmJyY5qMFduA60oyYTU5qJ+l
# DATA szFGaGw5hp4z1bVO1LX6/2n4VOAKsArZnsHka3ykClUPLuFheJRZVDIASezhq/aeROzI1HFjsGtomWIMIraHHK5b8XRdsvn9eNsn
# DATA CWVaG4NhyHWO5g064e/Bg+JZtr1WBWQaVF4vUGioLNpFUcLC1phLjqXkwi514bEh2yhBOZ0AkaHT8Cc9wcgE5TTrhgGdYdbKjKnG
# DATA VDttyqlsoD5nkByx13cesibKYC++wFk26jgD1Rmo2xiozhx9eczRlWbmDRdWthf4FxFmg5ydKi2G/p72eUCCraIs1OwR1utRKKyb
# DATA Kr/8fKmJngZ0sLZyCG6Ot8jce4066PmWqo+j5TZ5Nctzm7zUUbNwwN+WtZfFY2LS+jsJ3FLyxqNRR0dHqS/d+9HCKTP24JPNs0LI
# DATA 23qWv3C65iBgeiON1sp+Q9mMfa08zfmjjTE22JaLNyurTMsDM69jNrZsScPgpMEe9qieLhjMV97AzJujloNvDl8xXxfemMWo+Yt6
# DATA 21IpFohdpxI+RurFBYrIJCLTJWyT1a0AH3PtHadfpSloAnC/eu/xUIDflJuGhszNjbV8Q0VEPsjPWlgGHNT3cZSMB9RCP+R1D+RF
# DATA Nv9gNTNFXBSZ5JxOeN5wnIaouBr0ZqzFeaQ0R1mVno6umvwZYx+zB12eipkmMwzshJAZJ2NJMEtRXZUq7TURezghI7IzXR+xB7ze
# DATA 4KWw+I909NRFmUmzBe6FqEqcR8jJwwmrZieHI5qy0U/xEHLourIujc0DmewtxuYlFCl23GRnxZ/Vip+vcs7P7PzM5zbgV04XLs/P
# DATA bHji8zwOg1W7kZivq+Av65Vf+uHNZ2PZt8Or4GTKRMks1b7WU3jGWTCm37MuGYBv8zQAs78x0NgY/R9yN4iI5QHG+oaMsWymCfNc
# DATA YbXKjt+U4341g1itw8s0jz+uvhelzmYb++3XMIoXU8Zr6SZ1+MaICWWY77wdv3EqYtoKJp8H+qKJZ+20Ygm24Ezzqr+C/lFU5QL2
# DATA hFB7pUxYH2nzuIWd1lcy3vRp0a1uGlveyJF1YEPqGKjvmIsjdufYqPFpN88Zl+8mdve9lCwmvUxjR3UDJvWbGpXMHcQk4jUL7Zl+
# DATA fgHVZq1AOuBBOBvRfAgLAuk0z6g26e8CTsNmF68RWJQh9OwTkJmBkJZepuTdx+WDmOwde5GMLaHoWUetZniyHqGOOvQUNRMbPEIB
# DATA 2Byl2LDGsw6esYkRxWsVylCahLGiN4ElHY6lp54rz8yBonrHbBNJLmMt94hB8ixykbNilzyawzEt4TDxCts8iImZVt0kEnyUmvl5
# DATA 4EQdopJRZjAytDNVeB8zCp3OyX7RZk0WMHuWxh14eeLEQmYf/7eTXx//4eQfQbU+/tPJb46/Pf7y5Lce2Nn0w78ef33y20V69j8d
# DATA f3f8Z7rv74+/Pfkt3X38B3r43+jeX578puDRp+/oyd8ff3fyK1C0EbSQtH9Jf399/DVztL+gR/6FbgFJ+48e3QVe928o2K8p2C/x
# DATA 9PHvKFp/5CcpiN/R398Cy33yhaNr3/wJIXViyTAqgiwniCzNneK+qkPNFCC8AS8D82r5QzVChNqmLQgSjJ1TZMaNB5HihSnaFfV+
# DATA Ew21ZzZYZrSupWg/wkPUB0UOnZ2b72Xdw1XDs60SuTxitqpVqTXT4wtcMdP5u9tRmHXXb9AXroztiMb6i0RlU7jMro71SKa2VixM
# DATA 6l5SVvYGhXbhpOwH/QQ69SEg5jSmjrT9ShnMbidFlOTehMptYQ+4+HzJYqFO6iAa3EVc+7xNiuy71PZShan0hnpzyjb1b7UFk7Wm
# DATA 62Jfnxp5h712w/o5h3WNt95uNH85PLdXOJJf5EC+0Ti+1TB+JaO41EST9Gy377U2lcsAVJs0yvbQVcnjzlt5fLicC7KTktKwz1IZ
# DATA 4bQvaehhI2Rflmxl9Zmm56GQaSf9o2l/mBWYtRcy1LmhkMUYijchUn+QeCa6At7VzGWOzSjxpNUsh/OWvPv8Iwt0p0ImZkVnWcJS
# DATA vSoCSqfJmKytvqLgTsM2MkwO2In1kKXKALIpvzpxKvoUOks7cEY4vrTjSzu+9CXypTcaUjaar2xo+F6N7X4W0/0CLHcHknYgaQeS
# DATA diBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiBpB5J2IGkHknYgaQeSdiDpGwOSrlWqYRCcESTd
# DATA q/bKveA5AkmbFeeN6NF2fsDFGgT9erlyUK2W36HvP5/PxyhoLcFbNT2/WesHtfpBE3irZv6xjt9tdP35x4Z+LfAq9Gi1XPQbXqVK
# DATA H7xqs1ireVX6P/3WKDa9WtUDPMsvVpt8rYLbA6/a8qo+7sblstfyas1ixbffyjsh82yrajcI6+VlbKsldSNAfBoHfmUe0Naut/12
# DATA Z1kotQUYn01Jq+aRwRKuBfCqZ9W3mieZR2HQaC/EsFKpnz+GFb+axTCoXnAMW60LiGGznsWwUb/YGFYblfPHsMpN4pJKuUaN5Nwx
# DATA rFUrl1fKgd88fwyDcnB5pRy0/AuIYaN5waW8DUhPBiEN0pPxzALptWqBX23lQXrz2Dy+Es6D9HrdVhRkIL16GESNpgHpdRrtLs3R
# DATA DUivRdZxtXnpID3e/llcZ92XqnN8us+thxZZdDmXkN/Mz3p0JrCNBZct5T02Pe4UK91ofzcX8hyh7+2IxvU4LEjc553fVXZ9y5I3
# DATA w/nm1+9VyDxZ23RNraTNd/bnVq2kIxhPbzzKWe7GsYAjBtoXjo1hxS2XgGrLHNDsh7PCU16wRTyfqk350kBhWF6JBpZXlm+HWnhF
# DATA CbEmm9Wa5ZOJqhuDXcJkFQed1mroXlbCBbtM1swiFmubSq5VjZSze33h8FQAtX7lNCorqO3mow4C6CCADgLoIIAOAugggA4C6CCA
# DATA DgLoIIAOAugggC8ZBBB1QU0U99g6LYQ49FmAhO+kwDJs5buSH3w6bE9qS9z9n/bwYxG15S4HIuIRe2p4U18pbj8tFyqFWqFOfWTc
# DATA m+8h1W27u/pxc/ddfp2piDujQgz+20h3e3vqCavX2707WptLAMjpESuLn3qPjJLP9u4902+QnoyuKDv3merO6D/Q6+w5xhhHx3Z2
# DATA P8vl5F0+BKxtRc7Q3blUjfbuUYL4+CWMUZ63o/nxOTgkoSQnPxXmj4LmXklB8HbZnMtPQz+6pc77oaPIauUejbosISunjKk+CgPv
# DATA kRw6RhLG1MEy5s4kbMoWL5B7f6HeviuW//KyOSUl02R/f5BLSSGmdo5aJEniQH+K7x+bIlBAxWSPa6W2/dMOdB6R3N3Cfu6nt2kS
# DATA QRU7oSEroowZdY6k0Pg19Lby636z/Gq1Wr67X9qne2Es/gQ33GejfgenFgoqQNmGjsu7+u7o2TgZQbAtHDwKh+MnSf7Zsr/47O1S
# DATA uY4IUUJGVEQ7+whMf5G7oaQXj3hlE3eyB2pHPiXjnWUhNqiYpAAfSmayYCLgjjv4cNtnZmPS85pcpJx4/cv3m3e5Lu5ZExmUdKFa
# DATA xgqcACDhRkm4rn2u5iSsjK8RjLo6fJbV/buqanyu2wBPgafYbsRFeP/B3mE8oolViU+Vc718Nv3FL9TFw6j9NJ7aP0lv8WB32qdx
# DATA 2ntzMuHaLUfSrXEa6eMsknrwi19gPnj/AUUoPAxjmv1x9qGfHmKcXFKZt2xFydhqRNI/SkO5+znP9u08kTKSOOfNi8Xj6yJ6JAo8
# DATA kD6UU9ztyItomqbbJvU7Ziq7pKvj83HxgKZ1uU4PRWYekyFv14olBapKYUmQWOOnR0xQ1nOcta9Lq5dgxKdmDtU6LRunZbNMyyZ/
# DATA 0NqJ2jhRm01FbVYKkF+W2M2bWHfh0RVqE6PIlm3RwjfXJ6B2FSrjYgrQ5Sf44O2gONI7w3g0m0an6VjrZ03nZC4YyWWlGj4vCS17
# DATA Q5QmdGWdhLU+5kvR5uO6UIw/QpfF+Z2wcAaVDi+g9WWliYuTApD78xlj1pOsnDA/slnKS9aSNzwFKvOd+YzQHpwsK8ytWdL5QX9O
# DATA 3Xr9u/zN3+XnsxkPVrZ6V2Xzd1Vy7+IHq1u9q7r5u6q5d/GDta3eVdv8XbUFqfV7wVbvCjZ/V5B7Fz9Y3+pd9c3fVc+9ix9sbPWu
# DATA xubvaizov99rmndpfRXThleqq9vT1xdATF0PFYJ00UpE1mhDfd9TQSvh6AxN5aQDkxESswdgk3mSPoTU0iTX5UkIfsGrFryAh6MG
# DATA KFrRiIVUPewg4KAFKDw0JDArYjRQLfefeuhfGWZgyX4Zb3umKkXDFOYNWhEMgyDCFKtxez2wDaTMn38xIQdtdVOn9VMnN1N6MWdK
# DATA 24JYr10WlDd3Zfu8LgPhaclvXjC30xYvXQrrXImTZQ1BPnloWqpwUSAzvgYrewPEUZ8TscAN5c29bOegNq7Ea6nny3Jih3KHJtNQ
# DATA 0YRKkjG07iuF1nDCIldwjJIxhKfJrCL7ivmnvPYiYq1jmcbz1i7oMGKezruaCnhAFVSm3MgTeiqkeEDvOMBORKEC7YNNxvKT9HJm
# DATA 5ECXT4uhb5+LMPtYM3JOO/YqJdOvx1LKVUtnLDljaZmxlOuqnJv5pXczrzSyrl9TXdd8qs4hy0ofwQMwovt4M1KmsT6eoGlCBniu
# DATA ke3PaH7MruZJpDSwF+S9qbkYBXBLGTxRU3yuQ3OO5ZzVsCiibu6jcVU3Yx6RqHSNvjKGzaTX88KDJO7y6ucoiVN2iU+0prZ0Bxl4
# DATA PEuYVnQreY9piPZ6FJqIqKe8TipHiTH4DiQuKe9fRCBHRgucepZZO6VGP5uK4cYycmB+dzURDjEuee8rnW1vGHcmybjPDhiFj4vC
# DATA Drvl8TzlAHSr0X0t98Rn7p6QbY2RUoPXmfI4mooZkWbSz4MEG1mmoPnKBrxxyFBDq9vTAL2Sdx+ZSUHH47ECbyMIdsnd9bCwjauM
# DATA 3g7lLrvMPZyRQF88Qu5o9Lukm1PlHdLbeGV8TfI+CGHXCLd4PzGq87jK5haVBMxiKWCNnadSl0o+TYbJZJIcKn1vqf68Sq6Lhqu+
# DATA J5k4wr7OZNaBBgxj0MV3lR3izdImDHcDTaeiwsCnKMvr0vMWy/OzZwwLPAuAnAFZdDwFiWAtigWqFOETDFJTHsL6ZDLYhiW1SUwa
# DATA 2NRLxTSk23s4oY6mYMZBqQ7AIQomAC96GjF8HjWPsnEohcTkabIs91GVByDRU2RmIwzMWFNKxul8IsWeOo0U9IbUc165QnwkRyUX
# DATA ZvMeYUSbB5vcRlqr1y1qxzGGuZVe5XVO5PxCiSmFNZmX+ZX5led8rS+vpV+kWZnGd7Gv4eUSaTQZC0uYBdyILvZtvGDyiEvWVNYp
# DATA Oh2rE0ZLudi38tIJ9n2vbpj5F96ZDc7pi39xZz8Z4pLe1k2SSWrzLf/5+LuTvwWQ8uQfmTv5SyZcfnHy2+P/DqLk8dfHXy0CLv+Z
# DATA CZbAU37hHX+Dfxhm+c3x1yd/6zH68ouTv6c/vxbCpQqYXsRYy28p8K+O/6zplQzGpNu+AeXyq5N/oN/+6BCWN3/e9lhmWpMERhKb
# DATA wlg0Smb7/SkzckRmWg2vg3gKdQ05RWwmYrORtl3IlMKoFzK8VQZ8tmBSmbkBgwKzMOQzqGv5lY95xwX1hfHA+4QsRjaiHMkym8Pp
# DATA XuCqMZZLC+bygJZcL1Nr/qirqSCP8jejsppbH6qai+HtImmWZKyykIJaw5S9JtQkxo5kuUFpXTjI8r7aWjWg5nFUPAwHTzNSE5nV
# DATA 4O0A/6OSBVu3E+K4EY2yE8izKbxO2MUIYaBRoygiIx8L8FQvj3huoChIOD8/XiBZnlLzVpsly5rTdREtT0mE41m6Mf48Y7yGWZ51
# DATA aH8pXLNXNqxfzqi+0aC+zZh+BUO61MslOWAG9GtsP5dBuFySVI/mofSJ2XOhWiaV5CKWBV7nDJHtcQfjLFLMyV0WZd74rB6eJAIK
# DATA lL6pjXVzjm/IcRvlUHubwC1zjm5ESSXDaH+yuxtb/bxDmmNjDViUD1KhAno/TjMTSkZ+stywy7tHMYthCAiaMB7x2pKhXcLaieUF
# DATA yjOMQuOFrPsWGlL5VrsRjZHDmMyGw37EsQg9Nk14g10vcrRLR7t0tMtLpF1uMsRsNKXZyCa+avP+LNb9uY17h7x0yEuHvHTIS4e8
# DATA dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIS4e8dMhLh7x0yEuHvHTIyxuDvKzUamFQPyvyshm12r3n
# DATA CHm5ZOV5W/hlreLV6nWP8s3zq+WBXw48v1F+r9Zoeo3moNKseNXmHNeS7m0v4jCHfqvqVSijA7/YpL9bXqterAVF3y9WKPzg5+/X
# DATA fAq7GQzq1aJfbnjNhudXGsWAbqkVq/T6VrESFKuNuTIJoka7u8gHrFK0G5/6QbkYlL1K0/fK01q16ZUPGs13atV8GPVOs9uoLIbR
# DATA rHlBrfxpsVJuFJsUqUqt6FNeUIwCxLTYbJxC1jSRW+Do+U15XSeeYLbU4eKvcyS8DhetLzV3IqDCXHy7QbNWq52Blsf1V9PypClY
# DATA tLx2PYiq/ga0vHo3ytHyokY3aLUzWl7Qq8O2NrS8arvWrGS0vGaj5vvRpdPyuNoX1xsG7N2f801TUeHs5edWANo2yLHTJNGLODeV
# DATA r4v+P/yhFn73tDWE5cbOKvibFcvTKXw2ZE8e3A6yV1uE7GXBbAHZ0w7IlXlk57TKUIWxU/XP9hhV2E5jY8AMYiu2EeixWy1wlVez
# DATA 77J8LdhZtcacOCUnDNHOweccfM7B5xx8zsHnHHzOweccfM7B5xx8zsHnHHzuJYLPcdpwGqGobR5K4+vrBjRGEEkOsdzQ0v7UM/Qx
# DATA 9AaDvXs7gwW+k0rxru7IXqdgnn0s05qfeviwe3uQr2Rc83dLnyTxiAL4iP4DH+quMS8/uqWPnWdxKU2fIV8/uvXDhRPpKoDb+KxJ
# DATA UQ/MDgUdqgY/abaSUwh3B6vXHKx2B6pfkgPV2+qFX+9Ba/ZLZq60RRzRIKeFuZ8kXZwt9thPaI7ZMkkCgazR2b7u89nPwxlF/vuC
# DATA tdqXHSS/aNX25efyl+q3b3BMPvPTGv3wSATqUNpadlJVDqMx8ySiKKTJMIIQDB+tlarGJ+CV+42JLKIbmD9fnp0cL0AGmWzNrLHz
# DATA nBF6pvAAJ70eHNP6QLPoHiJwqWr8ivnD59uIiC9UEzmQG2bWyfWI1VzHaVbzvDOonEG1RI0uq1BOsMYJ1pzVjlppr12OkA336boZ
# DATA kCUl2hWsgdFPpsn+JBz3LVHxa9NNuwCAJY3LP1QyNNbotaVmsRgDCOQCBYvV2K8H82E45syxxvxlyrcXolr8Ict7S99ItREKKej5
# DATA LkG4+C3Y6vyikRc9o3z00tGFywezaPG7o3Q2CKeiXn6kkneIhI6pE+951N8NBpchWzxjTaWp5s7MWAN8rjVc7HsDUZ6GxHfXExF6
# DATA Pc7R8Hex72L648NokrIUE1aqmG8vsjDMNiqGMRnwszE1yOiC1agbWSc6Z0FTcYbgwQoDRAzuC5aInmNNZtMyCTLvmKSHtFaQNzwy
# DATA 5of0NgZHmQEgbUV1sxyUKcpjcmDXH9WEjjL1KRnQ5MRRukJaqgPAotaVsnSpoArE4lLeYwh8RyOPwSujDhWUlp/qKeoB5X3BKGQl
# DATA qnfWkqZYeDrSWkk8I5rM2m2I5HO5MJMY1SQZML5YxgHROJrMIOTl6UwzOl7KvRnJC8xid6h0UzdDPb440w/LoHATEDcBWZiA5C1M
# DATA NwVxU5D8FGTlxOK6tTQVr4OZFv1wzLDhEDMMWxw7jZTunpaCnBOLZNSOVodU6KNIJjOWzuPUFoDEWDk4BD9pJriQeYlHabEzasrU
# DATA d1EpHERLlB43Vdvk1I7vvcVLm1m820fZ7Ii5y+1ZPOgaLT4VGXY0LrqN1eFRC0Cv0duy2s/AKnxSFpaygPSPGTzbXGEVgT6zYrhn
# DATA k8VZ2b1CQ7eVlDwEXL3XbCGAVao+vyYbI9TLrTtMz2o/9VrCPWxm+GENHmMsNRt1H9uWiXLkzt9OE1R1mOFt/rT6zs4gHrY5oviw
# DATA +j7qmBNsyqI735SP2b13JG335jDl2taU1Xjb1MSIssbQzJUuNgNLs1dnpDPLOZx0zfSUNz/IRFXlYz4f5sBcvJPadAeys0AmtjO+
# DATA veY9HZpkzMfbZCqUI6v3HsXMaupGDBOi1loVL8EwSaeDIwW/xE+wEo0UO6/VCK8rHk1lCIxEDhO7JNN+ovREQ4Gea/FYBoqPjNQs
# DATA tVyeFmv3tpLC9GCZKetQHdS62gysb5GBH9KceMC++3jSoeliloWYo1LHABSX3dGpWQ48JdQtfKK26FBP9oBXCdg25r2VMNuHSRuP
# DATA UO8XSZ2moniayqKZooBxWVxEdlmtZMv8aq3NL9PkJMN+BMlPahf7kckqeBP4nnweGQSXZGTJ+5DGzILHKnkxGWFHyv+kIGLUnQsl
# DATA TnariDtMc+Zp2GCMW9S9iKwyHc+WGdVYm1GqF5Nsegd+HDHn45FVq/jVVCEOKZYpO2LCyUCtnmrfDJwI2AYXQqtWVrp4mo2f4f3b
# DATA P8r8hRGWALEnX8i5AI5xn8ftEJK6jK7gm661TQZbtMn3AKJDn0btrkiJLgrkytQ2+zI1N6HWqYy0Vt6iMD3C4p4mwtEjZPOL9DDn
# DATA p9giKTBe1oz8OiuYX9m8hr2XUBHTGDmIjthNkNWxAf2SWTjKuysOP5rdUhNkT1xmrCFDqIdnh5VeRFWLomJtQR0YJ3ISVUfJWhEX
# DATA FGiEk7izNN/yA7HsrbMHYnNFsuHeB4neBaeVp9kEU7vT4BRRJako0Tq/S6cxxF4UB0TGEhtHU6B5bZTY/yUgMe/4D8dfeoz1Av3r
# DATA zyf/5fjL4z8ff72IEft/jr86/qZ4/CcAwE5+BQDZvwEXdvJLuv6vx9/S37+jv787/v3xd97JryV0BP01oGNfHv/p5DfH35z8mv79
# DATA Ld4EFhm9mcL4kkL4UoPJ/nz8paOJPQcU6JGs/GAfT0ep1GcU6HGUjJnfyIB1Htqp7YmB2E2gfM7eRgw0lktaieHyXeijM2F1fgP1
# DATA ILFIyLPzeC1V7G2YS8xuHx05nJjtQ1EdwVXTxPIFcrkYsXhkreG+qWup/mWRJTaa4hCg6WPxVUa6aHKRPLFwKoiCfpjScAoLlizd
# DATA pNdzOLFNS+3CmWIPwkEHq46RLIAdZYDqcMg77XkJZMDrJF4PUwmPuXAs92dWOUDSHQ4jnvxiLOF1xPjnEdM3vG4cTZdgxE6tdKut
# DATA k1xbuj6G2KkpcBwxN7pfxOiueWJbD+ovxaLIVQ3oFzyeb7wYstVofkWDudRIOw+y7VbX33QuAyVmp1Ucw2oHRz+h57D4kE8oUmBi
# DATA qQsLi0Rrkv4uGOyDcSpUJU7aNEyfqr0qiEA8wskxHONTWbIZSgwAIxmqD8DrUrCmbkZ2kmojw3pH2wSATyXYaAebAGtbMRkIS+yC
# DATA GXQX4ukye0BZAww+gh2A1av0KQVm4hHDOc61ierXALu0sYdsNp3EUmbJqBNNRqnjiDmOmOOIXTJHbKORZsMTGBsax1dm5J/N93gB
# DATA Jr6jiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZqYo4k5mpijiTmamKOJOZrYzaGJ
# DATA dYLKIulqU5pYr1eLms8RTcxedt4WI+YHVa/aanxarJaLPuVPo1r0g/qgWANWy//U96vFwPNrFc8vV7xGpdjwcBfu8JvAgOWzrttr
# DATA tRq9BcIYAF+1csur0DtqDa/WKrboQsVr1hFk4AXAeHk+wm7hddVWPtig3uw2e0vAXNWyBeaqtAID5vLL+frQrjVq0ZIAgpoVQNUi
# DATA ezUXq0RtGRms0tj2eStfqtWGV6V8qARes0h/+f6wUvMpjzxkbpmzeHVC7FKkO2tB0A8azTnSmXlggXRWPwOnjFuG4ZRxI7M4ZVSP
# DATA Go1wA05Z2KvmOGW9SrfRqVucsla918g4Zd1mp9auZZyySrNerTcunVM2jqanUsowvuj7NsB8WY6yKrvJSk1eHsOQtrtIAjMha8xZ
# DATA bqZbC77vBfSnErDTMYfmkhyVEFSEN3OqqVQZx1rFTHfn3l6psS+Q3Xhzto14ntYgvHS6Crn4rRnCc7dpF5hDdjlkl0N2OWSXQ3Y5
# DATA ZJdDdjlkl0N2OWSXQ3Y5ZNdLhuxSFofF4eqGR+ne++G0X+oNEprYwOz76BYOY1HqfwCT5o66xuejcFG+0jQLhiq1GrY+P7p1f0wT
# DATA vGdwUUaDI8qN2wj6NuVKbyZyYXw8rGfpXKmzVryKBFIWkFr6MFeoDmdBgwxByrGbkA9p44CKOYMlen+OsuWOHW977NgdN35Rjxuf
# DATA Ba91A44hs/tO+7vWU7ZEwMrEe+lR5SV8rZtyePm5OsN3GcCt/HHrCyZtzVWGsyK2LEdqdohc5XSGBYE8owjIK9UVzq5+9d5bPMFn
# DATA XTmtQ8fVB0KhI6U3JwdhTfU5DOmJdnKI087R/mwA+T4tOzeEnGjSgxp+dzbhChpOhlr6Xp2J53frCNwn2zom45e3zeooaEoYZU8P
# DATA i6Rt1uKcwk/k8eYUsUyw1DrgtEHPjtsCTlS2I7y4SzbZbNI2wpMvyVFPKwxnVzm7ao1Ym125nK6L03XZ1qBag9u6HL2Xvxklh+j+
# DATA RXGgHe6LxhokN9TA5l+9nNgF0LV4BULtANHXctrwPNGnqz8eQW8hUjIsxi3m7Tzd350jAY14HSgD7aggTDelv+dwSJRo6pKhJzOM
# DATA Wd62XEKfTT2LbMkR4wh7ObMfV8jZix8CQB9bsGWMLa402O+cGl/9fNav6gsZhKtZXhZnO8bYrmNHeU2E2VPClCa4qzMdG2TUKXFV
# DATA j5qo6u85XNjaePprYjlHUFLrS2ityukiauRc1S1KEirVvddkr6mKp1pjtLV8s0vSu8QHkgIafxWz9Y4EcT4KlMVsstq3LXyk9OkV
# DATA 4iVEszf6gG/C9WQ3YG7QrJUSPYtFxYWHO/Q42gX16Yx6IWiVp7P9/Yg90ABG8MqE6iCSCTAWgCqxqjRGYQ50BEDFQNO4hIHGvnHV
# DATA 7iCgQqb8jP3xVDTQg4FCcLhvGLFQoIJxmspI3o17LJ0yFf0hVnb21FbeyMRH5OghTcTRWKJOlEkSsawyPI2IjBeOqc5hgNuU7fSC
# DATA GLu5EcyZu87cXWnuLpg2zuJ1Fu9qE/aGKBw+YPU9aBb3MMjEI5YxW8530nzZTApwEg1jRnQUVqnuvSVMwYXhhoXN9mdxFzjDbGCk
# DATA 0Ki9dmcAEPLwNm8C56EJCwKH5j4a1w3TVPueeKj/MXMCMJ5NEho6wqkec9kOH1IDn8GEUnZAuD+JNL5ycchU+ocUUpeGapMcuKoW
# DATA Bk6WBoS4DHuOItaE88IpKjRF+K5NbddkyOgZb4/CO2JADSjXV8wIROItOeD9TYrBqfm5Y83wwkZOAYU8iyadGPsdcxBUyXAuGBbt
# DATA s4QKlZes5L0NzhZ3o+xNY2hXHzYX38UAExAr4a57L5pyP8vJgGkTTuf8bTi4ZiLr8eEGsE/WpfG+lqM0/b1O5IeYtWn2jur7oTJZ
# DATA EM09DSbCI1h/pIIepAWmY6SG2qmNLjGTPkBg6CmPYIKpjZY8skx4SGrD0o66cSeUElT4TGTlQk23MGfRMxrzBkfrUvkBHyk25hfj
# DATA S3Q67/NOT3VIZDYpwJPMCuNDXfw8fVSknBjwE2W+jqDEp8Q/LUYaJymvVFnyHkfRU6aEwC3LPA/kJd+qqoVWrMzxZdh/KtwQqC3C
# DATA QawdxWHKk9pwf5SkcbpA5mBD7DSd7ycJdUycn1kXxK1ma1I0+7T1GHQhnGjLza0aA9zb7MS+BDL0+6i+eh8MNdcQVVf03/U05RIo
# DATA 0Q9yznK0WSpvocteAin6vXjKs7IJdVsQghQopGLWcM8pApOXAIt+OJB3ooPk1GaNi6dZ3UsARd+nDki3ePRSXaOvy0UKb9Gke8Hs
# DATA 5Bd9/mZxceipaWpjcf4rIDjH3x5/efKr429P/vH4K+/kCyBq6OtXdPnrk98uknH+mVE3/8JQm/zdx39kSo5HP/3y+HfHX538gwrl
# DATA fwYXh659d/K3eIJe9Vv65c/0wj96J3+XI+1YMB2HxnkOyMIMZjPatcLIgucXSI+CbEMVLnCPu61DQLkPlUW1H7Fi8FM4nAUnPNWs
# DATA RIaM8iAKhuD+YD0B570o7PFbHP4mN8fk9n7V9BurMC4PfSNJy7pFrjs9nofN34qRw9zIU71J/2jaH14k7oY32dK0p48a3+UZAZB7
# DATA vBUTtzvszaklduG8G0xykzbmmFzPtMcaO0XUdJj7l0E4GaqlqWzyGafiil7YQy366WzbylyCSot6MUzryHSBg3sBf7O+/q02PrJ2
# DATA dF3Ym/Uxd8QbN2hvMWhrsM12Y/XL4Qu+mnH6IofpjUbpzQfpyx+jpfqZRJsB+erawmWQakx6hJCczidE77/INjGwPdFPhhoGY5WJ
# DATA zHRpQMNgF3Y5oUxBN0SKVDGWO8lsImyKbHzVCZej7PQS5BUHvxm3Rk3xc2NwaJzrevQ243ZKN3Zng0hvieQlLHgVvXQcdeIoLZj4
# DATA Z+xi5WgdxOJ6jaizDXvR9CjnClTpYJwuY6IZBdyRROUT5AA1DlDjADUXD6g5feDYaM6xif16Nfb3Wczv81rfDkbjYDQORuNgNA5G
# DATA 42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNA5G42A0DkbjYDQORuNgNDcHRlOtRdXuWWE0fi94rmA0
# DATA Zrl5WxJNtdL0qrVyn/EzlZrn16rvVINKPjs6vWY5WOSf1CgB1VrjJ36lOs8/qQWdWnMZ/4RLKR9MtdXyKrXKf/RbFa9SKdOfhtfy
# DATA P/WDptf0/EbF8wOf3lX1Kq3qpxW/XvSrVIYg5tSKfp1uKdI3uqlGN/n0QO0/Vlr0aMWrUgjV5qc+vMg1r0b3VOu5dNWiZqteXgTE
# DATA SISKZMIXfb859GuUL3hRvQw8z1xaO61uK+wsS6tCz1ApxmR+KHZNrRxk7Jpaq2xV4Jp8OVpSm7udqN7pnYEdwxXZsGO4TVjsmFql
# DATA EQbVU9kx7V63V8+xYyg+zU7bYsdU6y0OSNgx1Em0wshixwRBu1q7dHbMgFrBqfAYOI0+z241lBeL46JSt+jYY+dehf5tft82txts
# DATA PmRBno6ksXkzvNlO9hYvi4VxXZWWrJ+SheVhqdKry59caJ6yaAxQhkdR0/vnyDVSxHMppjBhGXmB/DGuUUl2E8aV7c/xrTUeFUSD
# DATA MsynP+pfbWGy9coD4kpazQZlmc+6/Bx7aUasDMhBbRzUxkFtHNTGQW0c1MZBbRzUxkFtHNTGQW0c1OYlg9pog1BL+9zafX3daMbw
# DATA G93r86kL9VgBfeDSrtVTKbMq1d69WPdee2wS795FO//o1oNMzQuHVSw5lxHlsNJ0wfQ1z6wxJx/cuWF3btg6+eJOD7vTw6edHl6p
# DATA NXkpp4rfQM2F0lwWuDlZfK36Exeglw6tObz5MIqe8glHabNn1JrLxpaLU5uLooFS5W7LKglliFYfVI7uS5Cd0+eNFbhtTKXanUB7
# DATA zqM5UjQ4ugTNuXdHONQ8lR42VUrZsJd7mUD1JYjPPWHXl0ojmSCqN6c6QWNHEerX3UvQnXskR4nhAyRTTiXZwAUupVxZe+4DnLUO
# DATA jQAdWp6McDBZyLzEXqjZJLpg9TnlgTHS8ZkmY04ZIDvcqhNiTs1ShqELmOZ6EEuiPhOFFwl4SKjOHdbn3qiUqWt2J0c6ozNUQzg4
# DATA BLdwGLGEPG7BQhUZGoNByXsv7pnmUADuYbDYFpWK6ghRmXh9+nESYcFqcCRPcvdyGKYSHU0UUmq1XAdF5R2NDd5c0a6mSQWW2A9U
# DATA ANQ6KJpSX/rwDU7UiXjoZNKjPRpSVkkG6FzRx/2pmxzh5DtvM6DxhKUAaKSel/iZG6keRTgOqE5xy6RV7pBx53TZ+Of85LFDTjr7
# DATA PbPfncX+wlns2yIlr1EHiBfzzUL0eo7kWzHLnys4CkTPRx7v5V0Dkbxi+aAbL6dxGXzITOToouGQthzUWcmQ1iYFPW16hGNVpjrI
# DATA xI+FU5TwVGWuILGrQUpR7W4EsfGNiTwMGgC20Glo431vMBvGo2RGU0RjE42okicQsRlHgwGk3TGG9pXiOtlfo5L3o7bI7ZNhgk3X
# DATA 0FLqk0mqMAfMs9Fvt6PxNgw0vosTo2PxAewiCoJiR5WXao1ldrHJx+dHIt6GcJRCSz1MWUJdWojWeB5Cwnqy7v3shvZy735bWlBK
# DATA 5mXKS9El7/0knWr7T8SFmP2jY30XGSTtC+wlKN9Qfw3bAML21I1QVWfZkPmYvOgiMVbP4Gw1Z6vZI4Nztr68ztbVzMnrlHB8nxcr
# DATA dX1WAmx89NqCUkJaj+EIB9Buk/aTOW8K7EZgwCQ70bTjsOQ9zMQAcQpHVNoM2ofLkJ0GoaUfyD5N9h304o6X0nS/Yzwrbd5KlmkG
# DATA iubihhqQnGJxfGSNX9b6EJNROJlonhAfLsF74PVZYiSqM46LtEu1zo1Kyp+Un0x5svSPGRDRXOEcB3Yk4nDkaeV+SgYDKwVLCZBm
# DATA 8ZyriXx+TbYEqJdbd5iO0n7qtYQ7zMx9h9VnjJiDgV4ajeEPTZQ1N3872Q3cqpLD1ffss9nDyCz+tPrONttprJE9EStF33lHUpXl
# DATA g4zH2lsoK9C2nw9DwxpX4Vqb0fJ8hpOuccLzgr+441UOWjkwB5LincGm9ctSOlehyYxz4r5JwHyMJS/HbLA9gIhjPIGQKep9ZrbC
# DATA XisqTc6CSIwWMTPTGqQ0jA2TbsR+/CnsWRh+2oITlJLtTIQD0kh1Riw0pI3sqfdzGnBLtn91Q1+qZ7bJsaWRT4rJGi1hBsArlru5
# DATA EdEzltN13pbdqniyyrdlCT1eXUK6GkshPR6zDzZfQtSMuSMRjzuwL9DK7JP9I27Q0JO6rqx+ix1o1kDwvKyCiNRqAvVRTDlQutjB
# DATA qKyU85eNnYKbXzAPNy2Yh+FkwKKy4WCoC+Zx0mMY64hGNdZMPcQkj0bQ/fzcrOTdP0hizIwp741bv2C7vrlUxtS/YHLWVbNETA/P
# DATA XR52xK+sPLK+d8vy+OvV5aF7cSmPvyaDZaEjm3U6swGryWIRUJ0kVI1DT1YVS496KV5JwHlsGjJK3jvUuo4KVIRkhiTxQFSOh9yL
# DATA JcOhyD+TcTEUlhj9FCMHzXrx+QsqS9HNL6ZHmxbTo1m7Pd+fvcEi1qo3i0afJEdZD6bFuErehzFNd7sz6uj3ZSnKyCfrVaHMwgNT
# DATA m/KqE86EjnfusrCjffM7sbc27cTeiCdd3jEwggOIGsfIajx9Ubzuz4Zxt4iFQpYYV+XBo07Khj2khaawzD8MNZc6W+e3eXsoYdPb
# DATA UUhkPKltE9BChnvo3OW0mKAzlVbe/pNtjLb9Z65I3t/7INEbDrUGt5j8YnHz0j9DLUOasSA7dCmrhdPLYaI91x6vjIWW9pMoh0L7
# DATA P47/5eTXx787+Q1YZcCY0edfHn91/K/H39Lfv2M82h89hp19ffynk98sgtH+K2PUvjz+Ez37e4/+4gCPvy5QiMd/oG+MPqP/fXf8
# DATA lXmJTVKjm/58/BU+KY7av4KKhvfLe787/reTf3RUtOcAym22OfCW12R6qLGrhswN8WIhrxZ4ZsTbrCKYeJoFAGgo3AksI0MdgMAZ
# DATA 0IGOQTdQRFeqx5Mp7xnDcz1ZwjJOAXg61pLToCyPpiB2vsOn2b4+7iKump42XyCXh1Cj0SIcJPsZ4ot3GPLL5zncd3px1k2/FU8t
# DATA fMfFMdRgSqtzG6ihiYzgnA0On3Z6aV04P+19wYB7bTIusKOL5v19GnfM9LKgjaw0wWEoZCQMWSQT3Z3a04r5jSKNP4NKSpR1Tqzz
# DATA VSCbSpYjJxF7Fpkwq48JDKmIBK+BwWq6wFZbXy9XGzFzrey6AGvro+8Aa278v+DxX0PYzjDsvxTLe1cz5F/4iL/RgL/FeH/5w71U
# DATA xHzSzSh/s5rPZXDb8gnnQZIzxEDHTKrbRwipIGcYJzN5lcR1KkCndBhi4cssvXnSL7WjFC6taIKlSU40DdTZsQUVvW7cM2w3SvaR
# DATA p0gmGzLbJspc4201OLJCBgX7JaLOU4xNCk3GdUy4V3xqmHcCCW0uTnkPVToVGhcvzUbpVEwF5EtmOdxVFDPQs6YzCmEYjmY9fJ7Y
# DATA RoLyvMJPwDbN5KiYjByyzSHbHLLtEpFtG4wuG010NjGJr9CuP4tZf16r3oHbHLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHb
# DATA HLjNgdscuM2B2xy4zYHbHLjNgdscuM2B2xy4zYHbHLjNgdscuO3GgNv8oNqpls8Kbgt69aj3HIHb8mvO29LbyFb1qrXmp/WgWK17
# DATA zWrRr1YG9E+l4jUDzy/TL1XPr9CnerFSHdRbXlD3WmWv0vi0WqOrXjXwapV3fL/1abFZrDa8il8M5rI0avUq3fYc9Mxv1OrV2jLo
# DATA WWux5Cplr1YO+kGjclCtv0Nf8y8wYeUpbBVKQaUeeA2/6DeHxVrDqzW9RrnoN+hLzavVvXqTvmwcMb+6ELPABySu8WmxSoVaRF7U
# DATA 36cAENtBlS7kaHG8kzP/sqjXqK/A3KkK3IknfMLumVT6SoZ+8xsMkmNVg3q+BZhgKQAYNp48XUbWevJws5mv9r0ef9f9L8uhsvhr
# DATA tUn1hsLYEhvHzUhj46RFWti4KGjWgiCPjaObapV6Dhs3B5ITbFyr28qwcbVOPQgaGTau2+m0exk2rtWttsrRpWPj0P5Ox8ZVtVEg
# DATA JoF+ZgU/Dsmc8y8G3/dq9KdKf+rB9+0g5nhx7w5pKjEtYCsw4ut9wIod9NWOuT1NCsrlu/POPHH3FJoHhwVeJVuxIqaiAXjV+LNN
# DATA lwpKNSsvvOokH4yn91PkDBIzX8Kuau3i017OPNNOZVKF/viBNvnZVxRPycLq5EB22odN/XJlAT9XXs2XM7lfsHNgjSlySgLZSnAc
# DATA OceRcxw5x5FzHDnHkXMcOceRcxw5x5FzHDnHkXvJOHLK4sh3APGIwt+DvffRLWlzlPDb8h2KMJwNbGJ+dOtJOIEKLT/iyc1oXrf5
# DATA AlWLt7CZbsffvU250RmWPqL/RvetU+Jv/jh/DI8ffj+c9ks8Q9/hcH7glwKEkB3vW3JoPFO+hRSX6fY1ai47tuIOUbtD1JscoraP
# DATA Nrmz1O4s9Rq95Os9Yy1Hgwv6rO+Sk9aPzLlAqSOFvLKaOdQrB1aVIAufJYYdfah0mOUkb8Qq+9nhyXF4hMm0HJ6E1srIOjm5sQby
# DATA W6J63BZGVBcEKrw6NB06OgKne7yJ7nEnTGehkk3Dp9V3okulrMWtH8rH1fdSB9tNEs7oH8nH50EBOcuLLUUQH6wWQdS5KiKIZJRN
# DATA jrrQIQpHB2GaKSDi5CQ1LyiIdxJ2m8zGY5x7xkYDHEbzJiILmQLPIYfZ2QtGTS0qedSqYxwdntPR4fGwOzkqeFGYHnFDOb/u4Vwa
# DATA rkyi0qp/F6cYamqy0qmG7TCZwYzMyqYzS/tUcyMWycUZdDlCHYpcNZs5mREBqxJ2iWAYUFB9cO/QRWTK1ErPgY+Hz1A/4C9ta+bJ
# DATA udSpswQ8BwXz4cYF84iqehFulSNogFvKoXywuUAlMo649XCz0Q2EQTIoOOqP0HC0bijOEUKxCorh0ZhtQ2S4paYhggNY25LxLR70
# DATA kxlLj55f3zWXlCsrpTN3bu9t2rm9H2PnDDQ8ZhNLGZkmKDTnw67AaTLWTacXT4YQJ52NPVUwyYQl2PhXUS85pERNkrZ0d5MIX1k3
# DATA bDbqk1EFdQNbxuM8RZKL+ZWViDVIblkkT1YXiRlupUyeTMJ4IHopIZk1plDo+xTGCey3RHK4S9MeGHmomoaGOQlVc1Ca1YAJa6WZ
# DATA TEkiE3sTEZbBkai9nbtg8tG/+W3l8aZt5UOZk9IENR5TFTYFg9oNy5mm7rJFCIY1D+M8HYWqxzjl8R7TfPBosTFXIbNS0QxXIuFT
# DATA FrVG6cJzeu6imIvxy6t1/CLIiejHnXfLebc28W7ZVcx5t5x3a2Mv1kon2OV4t1h4ywDwQm8/SUQUT/u2bqx+7TrfF440eLYHbMGp
# DATA JXRTbBhR+5D1tZy3SS3PMJpphP33PFFVC6U7neGucnvphimTUpSihGqeN11ZdsW4fiq8u3aCnhu92DBmA6nC26qHIW951Rt5ozFv
# DATA vS75qx1kvIKEWp6och0b1bK8n0zdaGKmH1xwTfmK0Au7p/uq53ud4Wo/ll8K2IFAgcXRhO4uBbn7F3xZysIyjkLZdENBvKnlC+d6
# DATA WctMQvlRFPhwkU6V7L6yTZfskjTxWMyzMY2HU9mQfkeCOKcBJEYKBiOrvdlqlk8m4n4VYiz6gQWV6AHrNY60l7YgMwa24dgrEu6H
# DATA sey6wpZ4wUjR7KHkGchdVk9LHhdagQc/C8jC4pVZkNCrTLV1jNfBmhrHI8FYIUyyiI0EIRYUWUENh8Yg6dg+kuYpwnwhFCjtVcR0
# DATA tg9+Le8UyNYw1bR1pCUoWa8yk52csYV65JntAnpP3JhtGI2XRVa/8IZnNtQ409OZnpuYns7WfHFtzZXW4Q1Uq+YTHeZ0waIZNrDM
# DATA 0LdhdnKsQCGfRLJMmGorNHuIZZe487156tY3X/KV/5ZzOvdeox50vmHpY4EI1xzhasoJP+vMolwIB/xtXoR7/rieNNNOgsmCvOto
# DATA 1BHz2+hf3fvRwmk/3sFHhbggbm49xV84LRsIi2fHVrQ9NgcHPwyPePoCPWdjmD3gJTuZHI3MoiD8ifsU0vhIlhdl7gQa4Tg84LlL
# DATA yXvEy1lTbUGpe5R9hloJl7E449jgmV/rCrEeTlaapnVsVAnmK9Obz8YDhJrGz7B1XZYhpXpfOdzjyo2nDFNGFeogGuzPqLuwYWX/
# DATA fPLrk18xlgwEsa/585+ALmNs2O9BFMMvJ79epJT9r+bHXx5/c/w1UGT/xhd+f/Lr4z/hUsE7/sPxl4wi+xW+4wZ+3cnf0x+AyH5H
# DATA rwPI7Gv6+UtGmX1DAXyL306+oGC+Aazs5AuPwviSLvw9LgKN5thlz4V1iLTx1Av+EJYr17X3VRBJw8lTrPKFo6gAtwfNSic8dxyH
# DATA Mv3BIEMzVByV5jUk6GV4sxEHxtrks3jAbFRq0SHv5qSJZTgVSGqErfrUma2llglMOpKB0kHLbFvR6jCuGl02VyqXRy7rxnIOMzV3
# DATA /lBd4Yq6QC/DuGfupEonNXFywfAynufHKW9AQHPgnWE6qo5gtlmpXTjFTHc2vZifCwfiVEo7/ag7k20iA2HHQ/KDQc7ci3ms9ur5
# DATA QXEYj2BrhwOq3NhHcld7ehmdIVbYJKKABaQQj9AFixmoLCNpkwODb960aq42cfJN7brwZWsj7+hlzgK4MAtAc8u2H/hfCgfRVQ76
# DATA Fz3mbzTkbzniX/qAL/Uxl3ibXnYjms9lcMtyKfYimaOn4pFiCreX9PL79jgbpn2K5T6vm6DRxdinaSwjRhwNwzEnXF6LPkrODVDt
# DATA BHUJSy0amST7NXnElXrvGXG2dENsGeecqhQeZccMr5MBH0AQcZcdasOAiiBFLL0uDvzg5U9HyaGcjuiqzaXARo0jLup+MpuA/cUM
# DATA qrgdD5BVsO4YtELjEeOmYCyIBgLjucwZAgVyGiXL4VOOY+Y4Zo5jdokcsw1Hmo2mPBvYx1dn4p/Fwj+nge9AZg5k5kBmDmTmQGYO
# DATA ZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmTmQGYOZOZAZg5k5kBmDmR2Y0BmlWYtaFTOCjLr9cJe+TkC
# DATA meVWnLflmNUpT8q1fr3ePKi2au/U5xFklaje6S3mZNmnrKz1g2aDP1cBGVOfa5Sx/LnZ9HzK4WqtPPSb5SL9qz77+vMc1Ityvtur
# DATA LIN6VZoLUagEFIVy5VO/UfZ8Hwg2r+KXpz7cxs3T8GGNIGx0lr4pqC/g0PxGAC6ZV60UWzXPr9cAQfMDyji/yuS3WuuU13Wq9fZy
# DATA WpkFUStiOhBCoF9qtNdaAjKjuGQgM4qUAZkJji1rAbVqr1HZOH/rS15VKTeyV1V9/xJfVRUim7yqUm9c4quCip2qZvkSX1VnFJ1O
# DATA VfWCM3ArqBx3aRoqJ72jBZWrVerVZjcPlZtHyC2FykV+1OgGGVQu6NajZtVA5Tr1TtSxoHJVem+zfulQOdldWJRlBj3MVXkG4enV
# DATA KWO7NMX8s5+Zh8K9HVFnHoeFRfpbbRn9Df7PxsFhoS7+TxXyMNwM8lZqrHNr6ulZFuj8Aolt3uvyWfBsqpLJhcPiFitcX3/VblIH
# DATA 1s07vbazwzx212KpajUYzsqqNfbcQpzz06JLtA4dY84x5hxjzjHmHGPOMeYcY84x5hxjzjHmHGPOMeZeMsYc6kI8pRn+JIQWO1Ww
# DATA uwY7t3fvMzMnGad7XE+kl+Lzy7j6sdXypeHv3TPNPu7t/AU/qhru7meKS6eViyCGKme+GHE05q5ajMu7n8uruzNZe96zA/qB4O5w
# DATA KUPgMZdOlnTse4v+7g/84LYfIDo6tHsSQHtG80UUqokZy82yAu0oiropeHf6GUDyRIYgNdpLvehQOpCxnMoTsS+6xCcYc8lBRuMU
# DATA 45426yd4sWSVLD7t8IRutySLDzs7YeGgEFMhhLeVoX2w+4OdmJpG+fV6+VV/t1DGpi9u9Vh/2hvu3dsZ3tvza7Xy6x/d+oCqJB+x
# DATA 5FCRQcrw4XzqDRKasw7v1Mu736/UdmkG1mU9q51K4aNbZdzNj+lnht+nGxdvupvVHMly1ICdlGOtqg6cR3scvx2knlGD//7FPyFj
# DATA 07u4cntvWWHuxK/lC/F1P3i1rHOTQ737+W7pkyQe0bMMLpRIq4+3l7yyF4/itK9EUf1AFyZOy4rDRQCIPx5BZUJwAHieoYc7cxWm
# DATA qGvFrl0tqPFwPTLZskuRvMsFTiVR1LMKev71dSYjtzw0niyczzAOkjGkDh1r5QwtbqFD1mxFXenMvIsC1+ehS9Nn6GesOErYj3WY
# DATA +iEacBGWwTTqg2hOKcIpRaxXirCOKTq9CKcXsbVexEqd0kvRkXg4m2YNgHdtaU1PGdmNqMRNlDG6Ch17MVZExn0iVsyccj0uZbr1
# DATA +n7TeZkLRui93HpVLZgr4foVevRqwGVF+ilOljMPyQh776iR9zQlfROMiVJ2JVPSr5WXSelXbSn9RqVsa+n7wWopfcugQfQ54jQx
# DATA oVkVV6u8nH7uZivf7CAW1PI5ZveqZW1/rNbVr3E8a8Hpd9Y5zPqSMBe09/UBRko3H0S8p4xiYQah5dCt8ovKmYwJhUkDpylfbtrx
# DATA MZ8JuXJ6PxvPeCiUCcg96/JcgVzMax9h3OQWb781u3o5L5WDjx4NtBPqJnJvzv+U4T2zcllJR5CeTGECnl8kwnvw74nUjTJWtCVv
# DATA K2cYjZkuTegsuz/XybMZBOGP3C1KgJeqMGvPQHKG9TQYbsBiDppBsEqDJi86Y1PBFvlfyzlhkoG5+QNGQr1Cwb4tPQTZELBT+QbP
# DATA v7hF3sJw8xI3LzllXpKzP93UxE1NTp9xXKvEHcZ4VHAdCWTOIFO5e8tMRAR4wJpPpq1R6YUpi1xBcIo1x4wIVUGU04ahOC6NEJoW
# DATA a5ifXMyhF7DNxsZ+C4/WNsCEr/mhCM9FQpiFqxTtmxJDFTo1UxpmdFH2pJ/OEM19/m2WHtGYO2KmFyVQOouCghDJ9EgPtAyk5+4i
# DATA faoDHfeTabI/Ccc8VI8jGNJK3jeesPSYJDE/7E1Dxiq/n0xEWVeNdfNwU0EkW5afpFbMEQuHxh0Z+rZDhUHGNkHVsYnvHqtTh0CR
# DATA Qx/uvvDTBCvRD228KDzkIAyw1Bp8e+tiH3fZqlsb+XnjUVJgkAICEU4NQRgq/lMDeu6wIJzCX2hN4kxZT1i2ee09VSxtdNnCJ7B6
# DATA 7VDq75o03ccO+1ECcut8ssRMyHNjF1QVTUUms/Ah3PvqzchXMtv6IPgqZINkAf8AYC8ij7XkDsu2wagpoBKNJClg3sF7m8xSlR8q
# DATA 4Jjy4f5BEndZkppV2gBQkCylASphYuwQUmtjPunGu1OWT+k51n8jNBHlAJdJmY4zFtRzwtVJT2Zh0KEbDpOuNG4UHl82ZeXpw3NJ
# DATA rwefui47rWEtZVjwxrM2WSjWc6w/x40w7MIC8iZch6Wy0tjF8GJ+pQcSOw06ZGmn1CbXJfEx0OAK7jXFIGIlEYQyeSH1DDG0vai7
# DATA o7SO6fnebDA4UrwVFVN246RcUSXdwxypkJUFpU847CdKHZE6SOwEpSKe9NEOpcDQx88jasUwffHsaUcLc7b0xmrQznR+oU3nbVlh
# DATA 16wObe/5Xw8Le4KRQMMu2aiS+r6eFnZz1KSfC0nV0wgS2b5/zfK6SKhYXiH7opli84rjS5Fiyv3Gat4oVN6FRkaQ1IhUzJpkYLtD
# DATA o7HuxO59wNolwhWjqQrrE8ukid5Hv+Oet+LMckbvAcnsEexyoZFRvcnulZkJbFrZnZ7AwoshRXakbrqTDFY1T7GXYeei+vLUIlzm
# DATA YFyLCYEr1pCcF/THYYGxDPF4ghqdRqaZiYJzaKarss2GDPsh7iI7N+dtJZsbosW2Fjpb2jyFlJyasSi5NnAX1tkWbL0XzcrLsGaH
# DATA UVuJX9tUs//l+Kvjfyme/O3xd0wZ+/r42+PfM12MPp3855Mvjr+0CWMnv8aVRcDZ/4nLx7+jh79iRNlXHn35ki5+TZe/BZns+Hce
# DATA 3/MHZpz9g9x38lsFMvsSJDV6wa/p398qkBnH50vE6eTvwEBj3tnvj7+jH+j+Pzq22fNiy0ojR8PT4uu8ZGXIm1gHojmcqIvz5C2h
# DATA 4KZo9YgjtfIfQ2WRGfLiPUoO2MsTTjKvkkVCRPNYizJ7Zz4aDmdm27RZR3HVNLMlBXN5RDPxqaQLL1fX52+XHQTm7kdRSiNQRwZs
# DATA LqQLRpuJe0n0/OFakYU/phY4sNlGhXfhXLP7nqV3ns0MTA3gRWMI6cwGTOFoH+FvnKZQ7jlQTySCYuc8ePhjul80zQuaU6H3uxiI
# DATA Cds/B4AXe3RxsMAz27BmrrZxFpvdddHNNkyK45w5a+Cs1oDGmp3NCHgpnFpXaABcxvi/0fC/3eh/hYO/1M+FnLBQZ9fSgi6DbLaQ
# DATA SKabUVali9EC40yWlT2qnqiprwroqeC98+TJw8cFdbBUrQxzyfCe0QnZD7yyw8nACA2nREZTmqiy1J4Hnad6zN0Ub2aqgkd5DWWw
# DATA vAGAlMUdYM4yIyAPOBtPoi58I3mjwDYGCtxM0Vl4MDBGHWUesFUADpWYh4Kc4vin9JqMbsZOlfQo5aOU6p6245s5vpnjm10q32yz
# DATA sWajic9WBvLVWvxnMfgvzN532DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gzhz1z2DOHPXPYM4c9c9gz
# DATA hz1z2DOHPXPYM4c9uznYs1atVa+fFXtW7TV67ecIe7aw/rwR+owzV2UeU8KEtlWr5A6L+fVKPterwnKSbG/mMq7bjIKoN4dvqjaD
# DATA QFBd8/immmSxFQ95t8RD2FdZPKrzh9YqWTRq89i6ZbywusUL81tNw6DKEdL+qtZt+o3qYs1p1qjqNPtS56zkhfV2qxMu5aetS15F
# DATA SGmXlLyKRfPaOHn00IUlryqMr0tKXlU9vVXy6KFzJa9aqdyIRlKtNi+vkVTr/jkaSbVZPncjsZN34Y0kl7ytGwmSd95GYifvwhtJ
# DATA LnlbNxIk77yNJPCbN6KRBNXa5TUSisU5GknQqJ+7kdjJu/BGkkve1o0EyTtvI7GTd+GNJJe8rRsJkne2RmIDW8tNrxYEB7V6v9qq
# DATA HRRr9WHRb9W9Wv2gehpAdXUjOAsNky1dQ8Nko9miYVbb9UozOAsNsxyFPd+iYVbrUbNmaJjtTqfb7Vg0TD+Qny+Xhqk288rsznL2
# DATA qGU3w8fkCTuZ6LZTrcVr7Eu2TeRCxfx18Z75rQqLS2ZNXjIrNbFVRhbNcqGqBfO1Idd59Sz/mJ4FLt9smN1Ns8n9STjMrdGdllz1
# DATA zJLl+cUb9Er9Qp4v3p15EVftkJQX+VJE4gpYCARLDYuoT1Xt8ssFrVYLHpjt4J3sMVqSKnYbLvieF7cLreR+Olqno3U6WqejdTpa
# DATA p6N1Olqno3U6WqejdTpap6N1OlrnBdA6F9Gc+3FbARSxOgfTU8ExNYOKrtzxy7Vm0Kjfzc1Z1GN8eBiPacQhGeazMa7c9vFkpXZX
# DATA sTHfVMfYoR8wmvYHR4ZzxYhEignVq7ewv3+nwljEt+M3BKn4Hs6Zyynl8WCWehBs9tSL+FkVpVXP3/cqwffN2zKhHZmXUh4cRIzq
# DATA 3KE4/ABr/LvLQrJZhtY5UycI4wRhcoIwi4eOnTqMU4c5uzrMSiXly1SN0Z015CCkvaC4WMkBG214540lIXNzdMyuAmgoQyWDPmQg
# DATA YxUOvnoKSFA/mevm0xyyDW6EpSBB3+II8k1lfafBCa6mCZrhHCxB9Rlhs2DJGIOiToK38zfxG6cBEa3gTFLsayY1welpqWyRDLE2
# DATA 0APAKyomwc77p8dXP2ciay5YMd0s0zeMqbaDuJ1CKBGSI5ndQl3XOI5Oqy5ZIBl4Mrtkot44Leb1NbFeCfkzXYCeMvF4qAr5uYf+
# DATA LSP9GQsxMr0feiaqY8Ly4ObRNfI6sA24SMMhzwF4eYYFYdRcs0OTKlaLZqgJ9kbS9KbgHfap8pFxONmPrNBU7vZ61Ne2ZxP4NvAc
# DATA Ta4mERSa4qkW+FH+apl5pCzLzUpMVKWOxEBmHUy7npW8B8mQ3WLU9RWUWM+oa/SfMtElNZnryhPhROkiZbZMBpkdUrxmE/atKvGh
# DATA DaiBL5pSjGOeuInAiomAs/lfCpt/W9LJTVGKtHdKrEeevB3ziClqibweDZG4Eav2UNsaRmvZJ9cnL/l8qaudpi49t8fjMsAniwKa
# DATA Fw0/WaZDuhSAkis7vSVGKvIywN9bsOe1ibD0Dlb1XHvHG2JaG0NjS7lvRf5jXGXMgoMAiYjGZziVMlfm5iY4zMfZtFvjFd958v57
# DATA Be/B48cFNQ5Le+FhQWm5A2Ip8yIRWhxDJTTUSqqs1EilYGQ/4zSbN2iwHTfweIphew1R8bF0BrLhbT0s8r4VCVWJdYruQwl0pORR
# DATA OXacIEpYNwLNLxp1oAg6iih+So+1QLWXqmtfL7OJPGtelXUtmjPfgZwSdS04K9a0jraCKbLBrQ4YRuLPEBgpzH7RvmcDenKkJDFV
# DATA LEveQ82pQcx5dUx3ZKHXC+PBbLKOZvlIgsHC1Sqe5Utkgdv9tbPBnQ2+1AZXlcR54p0nPmfdrTTeb45+O9dpjNQZzjn0xFNoPPDi
# DATA q4lTbNxLeJDMi49rF/o8/Ww2Bk6w5P0Ee8SPDKKF7ujOOhCRGWIsNtLGxt/ORGO2dzYWcs90C6R54uu917Th9xjHvLlhQ78iVQBs
# DATA mXGovuC1O8ZKnErvPZ3gowhz41UdcdaTvTFJaAymht1fesOPZUzvgdq84pYPYbIhlaLFzWLTuPUO3nlHv18Go/loKENVGXDG4uE3
# DATA de/9UG1O5Bpc8DCs9KjvT6jMGPtJVW3a5TvVGFHwZDAuaKltcO6AKU77Em5XRWtFPN4PR1SnurYtaCJzP5PAn/tdomCbbsb+ohKd
# DATA RBDv5sUDbXmdHpGfxJPpDIrqLCVuxUEVMJt5XFtZUp77lEkyMJH50ZgVVcwNVMmjKaukj3nwpAwaDHRVT6343FEFdUdVuhVc+vXY
# DATA 78fazsvyXky+sDukQV/PcjK2j1YSV6T2tJ/MBl1ul2LOjmD5YeM5plairi4FXPLYviQLeJAcDTkIss/Bsw4hDm/J0INF/0nS5oFT
# DATA SczPRsxCVCGtA4KPkkOlV65N53Da19H/cMJy9lTvPRY3EWc3r7dovzE7nckap2BC7W1GL0WdHd+DH5iRmtm4QEIBsqhv54kRSPUj
# DATA ONhpOI9G+t6uYj1ma4PrEvO+uKJVekIRz4df3bj3lWcdEdPrGRlXoR8Nxqo/kwVPqy9iGXwaKJMcVGEchU9RwtJjou5hzbIbDfEC
# DATA e4alwAoUiswHGQuPVmBPzZQdY4PPzfon6mc83JAh/mLZ9p9//vHnH41uvfK9F/0/yvpo8DN0GPFoBqjq+OjC34G1y3qt9j21bjz3
# DATA r18Ogsr3ytl/3yv7fqNc/55XvooMmKHN0eu/93L+95d/+ZePZkKI6FAHEnd5nEGluJXyXuQiYz+yCuI9eO9d6jV4mZPadzLo8hI+
# DATA PVCisF4RqRSybff5sI3+/gnZh/pzkr7Coxc6/UHc9tTlh/RV3zIxD6aztvLP6Cs4koXhQH+fkenyyisfPrr/8OGbj7CB+tatW6/w
# DATA GZtX1AbLnuyrZmfTDk0mu9GrvfTWLu9mxMmQW2Dw3aFe8Q6ovnc6g5hmMLfuviJbrXtpCfkAN9/jo1FnBw8VvFs0X2/esnag3mKn
# DATA UBGhF7PcurW7q/1LpehZPN3xd+++Mr/vMx81Pkf2M/UQvYF6x8MRvzkLKOogtwreT1Vklr/748Irnud9NpVTJK/6vN2hMAyfvTHr
# DATA Ye+jX682a4WnZGU+jvdH4eDVW4/ffftv3n3vvVuFdNqNk1d/eouu0/Bwq3BrHI/xj/r+8ee7KnvUxtRoMqGh5xe/0BtVUw7QvsCL
# DATA 5bLxdXWWyB7ivdxpLf18F2PBNFHHKlT+62jwg69zQR3xS3AwCq//Czk8VIrTx2Evepfson0cUsDtJeTXA6xk7+LOuWvea1552eV7
# DATA fNpmaRr0FRXXQxgyOyq+82+k+7NTW/NBeZ+/gkr8yis0hYab8mdMN9qJR+mYRuGfSaHz5H/3VRQxsoBX0HEJNgB/KLE1kWIKtXOr
# DATA eGsXPwyi0Y48SAkJ/Aqu4clJVMJ+At5GvDO59dP7xf8xLP68XGz9rHTn1f9Q/Pj2rfwL8d8kxFTuJ0jYmyj+nVvvjg5w2sfqSfiZ
# DATA W7v8jBqI97il5xKzqxMht3Bl2aGaP/0ZTupSTGveDzxs6FX/rI8Dh+tFzzpk66YykVQxgL056aI3QH9U4t0PO+qdqDo/w/7qnd3d
# DATA XJ6mFNNpOOqgKvLjBQ+nB0x2qqu7VO08f6PcUVNdhTGNJip2+vqejudPyx/LD/pG7PmWm/hQ4q13u1Qst9Tj0eggniSjodobbt9H
# DATA 07levE/3fvb5rlx5c3QgR4LspM5XgrDYoxrw8Wf12ud0s4nFrq40VtZYL5/LHuuXXdV4zpNJOA0tB1z4Kybr0mnEIzsHslcsFiPf
# DATA X8DRW47kLbLz8LQEwxcm8xeelctzl/ZuqT0rci173/Jk/XiUzsYYrmh2YUVTJQr/8WnPn1HKpKfgHYM79JqC5+/OJ2Z5a/3Zx1az
# DATA /fgH9CROrZ4WM53hdvWh56yYcZaXaHiMRl11ANW019lwB4WMW0o02aDujc/5oeyxDkHZw0+j5CtBfYPm+6YVjWVN+K+wtgTHhjdU
# DATA HK8fJp2nOF2Df6jy0YOTI54+FWS+3OH6iJMMKDh0ygLTI9O/pILEDizqexUtD7YM5rRM71OLRHeFfgaXlJ75wwfNkqGYLqb9EPuv
# DATA pLma3m+PIjuK+KI4spTpUnoSwXYJJ0c/ZGHBZHLEwnbxs71b9OJR2JnhQLkZydF501S1q2/OMpBK7WfKiuFe1dyy693xbtk1zTyi
# DATA feYJupMkLYEQtqPDKeDKj3724aMfffDef/J+Id8ePHrz/hP95c3/4cF7Ba+cAOlhwuTU0c+9LoeWvYK6p0OJPDW3KBzma6NcUwMl
# DATA 2mHpEyq4HVVlbnPTzF4ytRPOGa14anuWlViiAtv5ae42/Hery7UE3aU8hU9Fce/io8n1UpbrezjsBeuyhL9qNCD1o2eFxaCLRVUl
# DATA OHTdX72Kp803fpsxp+XlNM0udifJeO8+LK5l4aZ6iYbs071RQu85LGLmGwMkk/7/7L37clvXmS/Yf/Mpth2f3oCEC2+SZSiwm5aY
# DATA mG1Z4pCUnTTFoEBik0QMAgg2IIlNs8uXTidnkkomXampqa7q7pM68wCyYsWKYzuvIL3CPMl8t3VfGwCVON0zp3NOW8Tea6/7+tZ3
# DATA /X1cC6xcFVcuJYqmF7IcrRB7CVsEv1Q8r6pFnRr8jWyKuvDxNf4QBtutdq+CyoLxZJS12IWyuTOaSOC1+pO5z+bKYoXtpvS87C6k
# DATA dWJkURUThXqqYcktPt91per0KGDhCZ2PTBInlnRJJza2qSTzF8LR+/vR2n7ElPGkt8fj9sGx3de9cNVi/5t3zpemTrpE5rkM9vzz
# DATA fa9ztlS5wpwB8dDId/bHJfklfHLjAnNrCZncqWB6CQ7ANKLfHqLLR88jD9BtPbFhN6Ys0eiE1weusYPMXZ6Ep6lpfX1z/d3bd2/d
# DATA mrly8CVISbEvzXpdUcv1HQRwKIsEgDdRSbYxCUVIuZWEXVsbHZFWf5PeyNJxMYzla7XlPcgAVWG6YUzK98LaGEXfEAsf/QKKIS8m
# DATA H9I/+GkunXAINsVtlIwwg+Vq0p9Kwr9IwBBu9iGm4UzW6R8EYtUVfUtu/PrNNxMSO3NKDSqk1lZY15I7eGm3E0rdk6D3Uh+1lAcJ
# DATA 3E/tITA1HiOyTcr9dZTC0tsD9OM2O/JA69D36flhd3SSdVJcI9horRayAy3g35pJ2mrhirVaKXeal+8/qSpxhFHsJ9k3ofabT/+3
# DATA snhl9aqv/1tcXFr9L/3fX+J/33qpPslH9f1uvw6sQzI8HR8P+isLL7/8MgF3cL5aNL6wYQxtDGjxRXPFYJippLfKgWtLsVEJSVu9
# DATA HpCFKVpBNFNcXVW/0KdJ/X3czlE3qH52ER9sZCkBX1yfyBZE/fN4Mu729C+SIfSvvFeshYT50ArJ9sjWR/r6yfHxiJPh6Qdw3hzl
# DATA JfV+MupB55mIqiHAM5IDgcaQHSVhQX7C0863p7lI5YaA+V6zaR1y1yD+JPuntER6YYhpR4vKKPthJqZAnBsWQHNaN9Xu3eHRqN3J
# DATA 3kXgA9Vw2Bd9RcE08c2FDmUlEJNyozliShsZiComnxKMDy6p+o4vf0txQwIPlbCUNySEooNoSg5VaVnVx0LGkNSmogFAh58mSzLc
# DATA xhgDY8ZKlqKqlaTLr2rdvJWfnqC/TMniK2mY6bN/ffYkefb5s0fP/vjs6fOPnv/s2WP4+8mzL5Pn/wh//P7ZH5LnP3n25PmH8Ozz
# DATA 5PlHz54++xKKfP3sD1AcX3z07Ivnnzz/Bbyir/+APxsJyhHI2XMP5HqU7nDcY+0EmfoS/8iFByR5tjWwOT8ynTaVvuSwSCeSAevB
# DATA 89yZnAxz9S7ro52z1c4Pul3mT9DlDO/a5rIS1lgn06mQcEzoTiLwnryP5GOopdyaEXOBtYDeN50RRfgHT8TERkC0xG65C46m+Qco
# DATA QTZJeiwSPbGmg2PYASURQrGb/UGpzNuiXCyn4ixGXx/2JohEEzSDbsp+K6bUAM0LlIhMgVbxOts6HyhDE/oSMBcgobkj0SJ/67Bj
# DATA SfTOfIpYv3XTFutvbmyt39i5s/V9t8uBmO2Mw27N/S7Kg8u3lCY+8m3wDQ8WT16NNnBOk1IO1m7SpzNIL+WAs21ZFFRaLY7aKUFk
# DATA QxXUSoHCu/RGwyjP9pxf1b2zxcrVpXPrffmNe7XyZXmwd7ZcubqCcpDdtEUW/uezL+D4/w4O+cdIID6DE/8lkICvkmefEiV49kcg
# DATA CV/Dy6+hIFKDRxV4Bk8+hGePkmdPscQn8PdTrcYmUsiKwh7CoZTUJMBFpT0iW3h9qNOLKjNrKkWk83SXUvFuih6jeaNeR9oj86or
# DATA wKNebw+7dWgr3YvP8+KVxWAa/o9nnyHpAyr3CIkfEEQeHowU5oRIJoz/Kb5DgvhTmowvcb7g57Ovnn0FJPGJ1nWDmEp6YEdbWkkd
# DATA ffZS8u2m6KCpeBl/L89aH+zNU1ydp9gwtv8Yu/lo3u4bEs93wfNfPv8YybpePNERWBps0r6wBps6auv3xoTRQ/8GwjmMk1/IJnAs
# DATA PnoNvdPjVLl7rbFnV6dm65QFeFtXG1vKF17I31uivcL68Y/k7g/qe5fLJTiMdXP2aq1/qMLTS+X6G6koewP1OFeIbnx9BHU6ImUy
# DATA zO5ZWkPBvlZLz9kD2LyiT3aX99ROglkrzxi6P96Gc7R581DkR9XsnYS+w8P8/FfPvqwYCqBOO538R1D4EVYExYAyPHuMNEDoA1Su
# DATA 5voPz38OO+xr3J64c+H3L61ZZSDD2EnmsS7t4UlW47anEL/s9mWjTp+EGWeBJuQPcLRgyRMa1OfC7ECPn/8cuBy7x6KIEkMDIhva
# DATA 1I7fxsgcD+tilO5CR18v6/ThylCQ6rIKcAYlptL4i+xZUAQPI21MWQH8ShNY3MuwLfE5mT+gGP3bbIYU+lC9lMJ5eCn9hofx/JPI
# DATA qn31/BOYE9rGeC19Rnvr53xu4/cX3U7XnXewjWHCnvBEYtXBln3+84RL4EO9E2S5qdux1QYptTQevJ/13fUtNmADubhXm/4bqIJd
# DATA pc/Sc88/QcoOI1vb3KiawzjHhpARldK1zc3W5p2tnebK4tLivf7W+ju3195be3e9tbl2e/1W6+7WraaksSHu+EH7ftZYQdyHfuqc
# DATA wtR8CZ1p7dx5e/02GStoEMyKb9zeWd+6vXar9bfv7bS2129sre9QEZF/a1S0dZw9LK0g9+7Wf6+/s3V3e6e1uXXne99vLt3rv7O2
# DATA 9Xdvrt1u3Vr/7tqN77dubdx+u7V+e+3NW+s3m4Q1S4YaXi2UXH0uLLZCpKsXDTLKNwJtqxg0urxRZShcBfy6euXKypVgif6daach
# DATA Nrw1n/+MdxjsYKgLX/L37qKYBlTv2SGY1HnzjEI4wl29mZBZXJ7CDcKOwgsRuoxMwhewcb6Cfj9BmvPl818KMyhvHildS4Txk/5a
# DATA Jr6SsdA3XFbj7Dw0luvC01wEaDV29xz+HE3fcbM3mbAPNDzdNEO26d4ufLVHYHb0XSHJV26tLTG2lSzb2jDLRjnIOPez0agLMn2a
# DATA Gl0Io0iS6kNZbgfoWdw94MACwq/QPrOKhib7GToQsxaEmBRUBzf9WUOn13DmbnM776AVTTOkXAHeyPBN6ko80m/SrukfL4Vlg5vr
# DATA cyKycC/BzgGa84S3/K+e/ZooKz5CWouk+DNURcBRAAYEK62q0s9/4ZBq5zqmReA+0FOZvzycBxnxdjZGE3oemYyc95LsRDlMqsLw
# DATA Xk6IafyK+JrfY+eQe/Aula9kQPgP/BY/AGQz8RzBgQf+Ai44/Aiqw9sKJ+yJWZL4vItbR3Hf5pl5uQq+gL78gu8N6UQwLL6B/QUQ
# DATA Vlx1oow7ZykQ1Pqo8eoi6q4uCHQsEOL1pm5qjWIpTjd205trO2tvrm2v422U7pVr6lvbKFN6OzslnV0lCbSPXnvauiorrl5FL1pY
# DATA K9ymf6CVQ9JNxPAJMyDIo+FDw0vzggJnCaTz88TpuOGtpB/qTy0ua8GDpEiLQCItwfUnmuIcU3yi/a5oRbxTQI+lCn6CgTiZfRq2
# DATA 2J0EynVzmhDUznleDWxzMkZpZWxGS1tW3NZtGJ51fHEsrFACbpos+ziqklV+/jNbrnUZyTMwsNL0Fp6YwiGR8bDXJfgfmH36Uy0N
# DATA B2DhE+qw6j33bI0/UhdT2VNj0mesxjyPNYbGTVTFlfxpI5+utFzrsYiN8p/qj3tpiR2C+80OF1b/KE2AqsoaDjynwaQbm2tcAQqi
# DATA 3+0N9tu9jc37V9VDr9cwOL2H4XM1Y8Ld68eqS+HEyw5HqHIJ6BUlIyYlKJdpOtT2shXLJMBgkdqkD0x36ZKqiG0D6OOFV5qcH1IY
# DATA U3GbdklNpEgoVgaZUxy/rIhIfsSKMZATviCl+dPo9UAv+Ba4rviox0Rif07inU0hEtZPPLG0ataF4Bx7NSOxS0Jm4MVvaOwgTMWv
# DATA kH8tuh0KqJt1D6hu2ZRWuv3ChNbtLJTjAnranqAsaF1cteTZr/nmfUxd/ym9+L2M9XNZ1d/TSpD8cgMlDD2u2+s7793Zetvjl2JT
# DATA rNJ1DGS88jsn58qSFC+j7ywzjgfMQrfsG89j7IUpzum6CloyPEtoMMGIrHLwBTPohR+Rf2xjIfAaOjt3qLfWCkZY7dCrlUoz6Qvp
# DATA gKz9Pyckh7N4+kQbcm3XT0dlo6Uo4qQ+JJn3afL2+veb767duruu9CTwwPPUIUlA57+2hQLWV2IMPeXXRcEg6mwENUwZRrTnX5GR
# DATA 7TNitr5mrcRHJKhbwpXoZlmbg4LX79M5hBJydVWjYXLnuI258orp6dQJ9sRU+PN/F7GPtKU8tdZ60VNvAPD1j7XgrTzqoWe24VTF
# DATA VBiD6sJUv2jHe1uEb9e13ZJkkcnFafycSNxPlI4ooGNMj3FMX/PQYVC/jEi15tiipayVH7eXr1y1R9PpHmE0Y1N5CNSkSNl42Vp2
# DATA YbKEpaP9uB0QD9nB8aT/Ph4yYqN77ZP9TruhLHqUi8GKOyhXkv3U16dzj2oco1yi+pxxyfvj7CH/pW01HInawoHAlWo8d0V4HwzG
# DATA oVevWM16nKyESd6Q+VbS2aJTM44E7cF0Rw/RZI0fwE+8wYbGkrj91hrM3Pbdd7YN1UUt49Cxcs8RIcIaNK65bDpD3ZxLAUKbxhjJ
# DATA yXpCG/0xn1HeUHAQ9GXNplgcbt0eB0ZDsA+xs33Kl9MkSS9zDy+Tw7/XS7Um9wmNoMVLY+a9wrdIH43dKUfHzV4mchBXjJSWL0aD
# DATA B8QKBn23vRjKrDYhR2ib6y40lcA6tKuH5PtaTpKStzpldN8bPCg2lCgzALHx2O0oR1O4copIfW3xMHRdiNr4+Y/xBvkEqNaXFrml
# DATA pIxNmsF6zA5BVuDYVlQvZFvD04BY4AZXdo7oWP7F76VwaNxLVPRP24VF6hVrdDSNxGCrsSmqIKBXcN8bb/Eax2HX0O1CvITHmf9Q
# DATA uXrn+onwNk5Bza3oLUtqJ961NtfB/aAupkoBRi4fysjacyoh5wNUafkn+m7//T5G62vYV/ki9YKLZNzfbvpbzNpepGpXi+GuAD5S
# DATA K8B3ua80oUlTNx2fr3Aey/HpoZFJjD5+QrKhNZTi4d8muBN8JR3geUjd5Vb3Q6qSw1cxd8So1GWC2SXqjWgNFE9DFe2q5SWEuXSv
# DATA XI5XaQ3X2yFlI69Fv6SrQCkKsAe7dsiITBvus8Mu9GxELrxS9R5Hf2KrRPaVu4YJnpMuyRikW85K6G+KduWUby2S2O8eMktgTcQ8
# DATA X/qzgTqOXckikrIhjtLSkBDCjexy0hEePZenMWSddM+hruoD3ke4OUgVtDXg/IE+D+EOm+J4aQtUR/KBt3fnO1D/t1yoQpL/ESjX
# DATA b4EpBlH5+T8ZKsaqSiDmJCsDdwbiKLKmAR0nGqgpJLPOrog1dG5B1wQi1J4uSjeIzCbp7f180MN8atYEyZe63jo+WJjrkgCOfNC7
# DATA T5mC8tYo67XH3ftZazyw46SQEXDKkkk1DLVyWPqq5lam8PM/E4bYOAAyE/8YLaw0s6TIQOs9CePPfov3Dkstj2i+H1tmRDVYdWiI
# DATA WIXX4ewO09X1S6gbpHWS8T9CclrcYZdNd+dqQXZAP5uMR20EkuCdoDQSwNdqLBlEEcL5N7YZRBM86mOIL+dR6rVPs1GeYCbXpH04
# DATA RhzzQZ8SyJKf6HUBa+EgdEZb0Q1pS03MwcbQN3Vjqu9qp+2Tnn2Vmhf8nMNCqoXfFb6H13vhJjbIOvVE69X9g1C4xBHf06h+VVpz
# DATA z6W1EEYMtHYW6RJphWbUHngIyupTKAh01AvfBvp0zY3fpnEZeRQP3Fmq0JPSRnJ2bjQhyuZwZ3uaycHtBXmn+jMrrws520fE0T6l
# DATA 04lcrXZzVzo/4jbwmPxYHEW+RDXDY23kEQPF4wJ6y5Y2Ft8/I50bqy2JFj9xFBGuJ4xZrJhdVECL1MkL5EjhyuIiinV5crlpN+eC
# DATA IznI/Ra7wqmTybcSQbVlXCYBGur2q+TsqqdXsL1Anr/PIEqDXkejNtF2WvDv1FlO2FEhBZl6Ujv8IyqUn3+sOlANZEuOvlf8hGpV
# DATA XKjN+ZUZpUJq8iLs5m6q5xztaYZyyqi4NacU8prIG5rGXK8Igzqg+RHyj1hZmX82nGuneC6UqsGipYon8npgmtZe9IXkhzknfGyz
# DATA TUZJ6CjXQk6rMUd0otrGmt0mfxOCsXDYvGJl6QxHjcIp017KColany23ZX8QqnyUm7FfxsVeVYIkFW6J3/jzdREhOBzkHJKvu5a6
# DATA 56TdoPxLcDcQjndWUkEaViBnz2ANiAlJq4/V2qHqH8Uh29p0RjfYoTBzlaSFYApKvXNOk4LFCnRSv4YRf0qmDzYaPVJuqknIPj0O
# DATA tVEqIai7efXhnkMIoKhPttKq7YIB/IWSgH06zLfRreO+jm8eU4ZmSh3tsMtRZcqmGb4lBqsOc7CkivWhTzIG2mYY7cmJrROyZ5JI
# DATA q9U11xivCs4infP3WHx+EOCwDTN3DKymqcfu5Kh70iYf6mIGy+qeFPckRFWJWBKn798XmHXENmz3k4koZ9R1S0TX9RJQBN3uM+fu
# DATA 8ZfbjY/iw8jP7MEVR0zhtnMjl+QfI3u95PDIcd3zPSt6yDohGgBghfzv3IZYN23aV1rw23durre2d9Z21nU8zMb6Np1YIaIED4Q3
# DATA rHTGjIuU7EXEdcbycN4mNxVwarTEAeVT5lDaD459WtuofPOlFScm4TIn3RzBqt2oMFb15XEDo3yvBRKPbkisEk6kZ4+RXilQGB2N
# DATA Z9tBwqljtX508E2agb9OFgevvvqqkYj1LNsB4lsZo0gIcnB2vzuY5MnGO2vfXa8kk5wTI6A/4IPMShfdH4vuDw7LENEwrRoZ6S75
# DATA 0WQwbic/hC2BFzst5AOKCx9lMLWTjKLPu4RahNm7OiLFUljGZGjCzSUYkUlAxTt55E64555RJZ+5JW3toDuZJEnPLwGqi5S+gsWU
# DATA nhUtEJWrBDKb9qHttfstBpZEvXJLuPkSD63Cs4wx/wfHXUoDb7lyCuaIEIROE7e0UhzID0tF2eIq6YWtVmDpweSaUB5UOuQVjiHu
# DATA AovUPOgiThut6YP2qGP0CWj7LVYJs1qdgk1kONPKBYzHP5MLhq3w+QNbRzlS7JEy8ibEpT0B4fMT9ozxtETkJ2LU478o8Cn0LL4y
# DATA 2QoJy4GQiyHFAR3mZM9IhPMPEBbrg3uvRKDhbO95x7mEVYvYr6fPPmcrNiqhgKMmQ9InkakQgQUFb4ogiQ3tPgcmU753vVTysHD0
# DATA 8t4df8xL/XLpjca9Gv9ZPluqcLAffz3PoJX7JzsjfUTmi/hQ2cwUjk/trZYZqLvdgrEGX4i/oXtFhJPif/eCs+NXU57XoMhmHnum
# DATA XKffCPct2CXktMYGfPGYSYDmArdbQo8GkOOHJQIFc9zSa3AlYRzU7uJecilZLe82Vj02DSsOZgXPBL+ZOr7fiFcEitmPaAvLcku8
# DATA kR4Z6o0+Y22SDBx9P6ZZIK+z3h4pxe80xYAt9WM+TI4X8mei2H/KAems8VU7y2BB5+7xsd9IYbgCW94H7jaMfKOy7PhF5fma/UUl
# DATA aMFYk/x9ahWyfFYo94DdQ6FkTp2CTQTvXNfO/qnfijhLTjkBJijYtbkj/J7xh9Cumk43vPbJ8AdT4xTSkqv/qX9w/Zkzk3KBQdp9
# DATA DZbCr8pHx+QFtRZj/rbkW+12hNOgnukZsAqFQ7L8kINdGmvpAn4pjncDx2r/E+kQP+LYTI8+BQacJzqe0KdcnFsB+0sJOpzjh0+2
# DATA mb1CqGL38Dgv2fYtnBg7rQFPxAU1g0be3UaT2u2r2fJPi/1OVwrPdS8LZjmYz3+D+eEp0N6vf6DAwk+DSI6viSR9Qv/9+Nlj4XEu
# DATA OpfDIXlV7HKyE/FNbzZNz8lxL7B5y45wItlx/3GFZvvJb72xrR1XuNvkm2Bu/gcM6VMKrnz0/BfP/7sQbzU/KqQhqnX7I8e1QAXC
# DATA NaDr9Me0Yz+Bmp6EbNQXOuZFAF6aBVFj4mK/uSkBgxa4rDAKK8tK/8xVkdp5dfG1q2pWDo5531A77F/Hdrd7hKx2j7xWCE51L5yV
# DATA f3ZGXLApotrsp3TzkTMiPbDGUKS3FxeLKcp5rfsuFKLEO9KJq4u6buxFYQlYGUma+2Wb8olL2gyd5b9aUbo+i63m5SvZZx8GesyA
# DATA dClVptZtqcwAMnZ+7gyfOlYJpKM8W0cn301CkyyXtfWf+DNkxdBpuoagR+9np3lp95LUI03s2Z/UsodjVAXPZ19Wvny2+t2zXmhB
# DATA GmtvBO5mcxvX57g4QtVxPNBO91Tpvc/YNEJuqGz9Q48wVuY3Ir5uQee1h7Ii+ZjqnSbCsT+nNaADqZkblaqJw258IRt3KP9Vjt0t
# DATA 2tXI9a8154JL86cKpZQxqN1ZVf7KzKdTcVZaTvHA5xEbt/u5wJ8vYvmhBdVgu4U2XsJqiS7yFBcY3VlaJdvqazu4GM8YHqyzkkab
# DATA Y3tqxXe+e/q40fI3exLMCQAeCoNajA940Xw5Hmff1LkA+iGumIg9V+tk2RD/EEWV5SloGCq82dOKovISLY7a4ZeawcMiV5wC/4Bf
# DATA Kif5r8ishpc7IVMkGCsFc/ZbdMahcFETIv78E3W12xgJFjMYcYKJc23q8DfVrOyaA75HYzegFfGjJcWDoBg3AMVmVb7UZomi295h
# DATA t4v2SnZ4mJGCEDpfUprDWeRqnhHpiqeNqVjfgz9+r8ZDfJ72YS1cfSNbPCoaLoFW49rq7vEA+bkTZx2GIHGhIAbJqRfHWopE77sE
# DATA XYp7iADOdHIR7l13YKw2NVkLNGpmHEqb2hu4iqkI03iwabNJIkoh8b6A2EEqki85IgU3m4l2kkg1CbmJgXpYMMLhuVMEy91fUV+q
# DATA UQb7v4sMKG5eb0Ule4aKKJXF+BtajN3FvdpIoxXRk+qSxi9qqDL2clhtERoS/BofjRhIXP39I4FD73TpMawpJgNATHDgUR6So1y7
# DATA 06EnwJBlh93306h18tm/F55cPOw/hd2PjOlPKFYL1ucLjgJVGqqET9BTPCh0RCgADcsRmNaH5EH5C1tm+sRaGFmHXZlAjOSiv/wC
# DATA teFgWEr3J90eJtIgI4Jl89k57uZCQhAnBE0IA4KrQxcnSg6gXTzw9Wg46LGJG29MxStY9Y0wH2rWx/3BwMRig8K8An3oEUJw9jB4
# DATA ByrsU+IDHT+GcMVwIdbCEdoQ/zjOs0uXYgGPPvdlElDgHWqJSw0R3jQoYYr6/fSVV1Rsst6i9i0To7r2/aG1HdgpyyxldzGsmCT5
# DATA vVifJRUIlGWYK7secTLlz9y4WVKM801hqcOZLVC9i3234AbUW3xy2OkwVF5RrsKrN0oYiidqylqGd4RT+D/ZDaHXrnDOtclxRNRR
# DATA ldy4vb2zdvvGemvn+5vruKxIzeCEECFjnN4Bg+0fHGedSS8bpee+1pD/V9ofDHoztp5QYeaEnflU9LnZTIqq0DSoXNABa+ZhPkQ3
# DATA ii3BL+sQ8inkttTGLzuXrcwT6hH+jNeuZnJMbO0jNuB9Tjh1T4AtfSrhwY731PTLl2Ft6VhcTtLroW0k1Lo6waNsJtPOtI+Lzaja
# DATA f11bg10XrZAeNKzMN8RTRqiLt4d7+sp2NrHRn1n8JX7haMvwwdyqstmM59cxxvNJHJOGzMxfSIz+DOZ6CumeRf5nEHIWxQ56bZbF
# DATA nBankgaYUf2dTdApT6y8iJ2hlwgIJ862TJ+jx47EosAMrSiK0DZvTLu/xbWJAFdcVxv8S5GKyTj4leJ60PLHwHwX3PHerj9zp7GR
# DATA EL2JXf7nbiCFKxyTlGtjmer4KSR0TeXAEZr3mqwNryS2brS5S8I8q/7Ke/qlUSE27QJW5qkI3235IBO8HaKrB4ZH+8sdLHYXSglv
# DATA UFhwkwk9I50YfWdBXf6RL/hiU3P3ntxpej/T/E5Rv9fOq/rv1fPqqv6xAi+uvdbe33OeqL+X2E9ONxYnM4zqMRXmMwyMeJRc7H54
# DATA QuT/ETtG/ATxUJQrgMFT/3kQIbFbsADICJth2aETZ9pTopEsYfSOVv83fL9R4iXYc1M0TrIH3UwvOqATnaD03/Axa9ZIMWVUWZwh
# DATA Ch28GkrPoqJ94QmPCrslpxZLyZ8V967eNp5X0aNwrnyxZmrxSROuoHQ1JAr9DII6Ci0hFhAvCZoxX3zbbZPRH6+d7/AfV8//Thz0
# DATA 76nYZuoWCrkeALhOxhPqsyPhrCosyw+Y9qO+4sFeBU/xW45/DZo3Ma0BrLLpuAeJ5F7pDtjR13ijaH0GOYLFDDkNuA9Adv6Urgd1
# DATA fdC5Ev2rwaSuVu0AnxBKqHCFTffRV8bOrZRHFNLuxAcBhLnB+bgvaUZiDoPoSGi2JP7yvJ0ImIQiOPW73Idcm9MTrzBS5o/ovINW
# DATA tsIrN67FDk2O2MlZ4UAlqyQPZa/ok8BX2jU26Bk5CAAqRYntteIqswtfRgBY55mgrzmAhpy6hFn6wtZsTzFb207qu5e4Y4bqAs9w
# DATA yQxWqC7ZlcLwS8tvPYg+0tlXiw0JJn4ixADCEyFVzAjAcbGBlD+DZxlhTwdxkRQzP9v+cVLVHfxbyRvwmO/hKQsg/mKPsbghEk4Q
# DATA IkHU64Duk+646EiK+aPlggxNP8UveiTmibWgOrwoC2VwjgSuBRuoMXfcbHzrsKU6iNYMgzy4U5alnx4YSz//nJ80zTLvP9bUi6Hm
# DATA CneHg6pj3NJpolyH9Nk29EL/cTsDT+g6bkqYzeWRKB1trmJeebM5/A+xfbJLbUxvcgvnyNOB0r2etPvAgXcSVHtYeePEaZ8bQddF
# DATA TGaO/yo3cts1PMa5z+kxeCFkcrVr5BcwEJi8/SJObBajzY8ugmH+Fzy5onFXgGXCdLu2WHNBqd1ZYGu1iCi7nj8mL1vGUGNP4ykk
# DATA c/qs8anS8glWEDrjWYxJjHsPcnDbLne+m5l3JTvOtnsO46tquYB3OgIlk4O94EKgEOdr8Gbvk1gnYjZmXjZHR4Sf7X1DBo4IYD7Q
# DATA HTpL5zHKpxwAFCZ8htVnLQzkajF5UoFcJQl2QWJ1odB7F2mM/3FgxvoGPhzb0AdCtefip8hh8KP2mOfm3nAAvlRjYkyLIJLCI89l
# DATA ZnGwqpThu/cMeJLi1ecP2gyi6XQIHc1KJGbTB6DyEYLM0GehBFmgA99kh4Mg0zlIZ4BIBBKVy5m4dDQYdGS4U4+nWlbb9XiviLkK
# DATA N+J8oaP/q4aNFu8ZDhsV5Xab9kMvQ0vx4EEfUzb228P8eDAOjd825nN6f9CbnKjrxrhTjU+HqGJK97v9DpnLuNMNO98gGvp5nRqJ
# DATA OzRh2l4odJ3prfkUOcIX0sUlrqdtwyU/2gGXytGebHhb1NbI8R/nLtmIhsF7YqIfpM7Dm4fQmJNctqi0RhP9UzXlfkdiuIL8q2xd
# DATA WQqTlH+pa7A14SygKghK+VKOsl7WzjPJWd1YmOl46YHLvp6sLgaaRi1b92HjjroH2iEUzvDgfsZ5JGFjs+JeuuC7gU7PPPPauYlc
# DATA o586ek3aLBf3SsWbcYSZji2TD53oMlf3hZ9dTkqLlXJyKSmtJlUR/OB5OZhosqWU7ODKmTGcfthmMIRUPF0qZjDaMUX5yQSeRguu
# DATA q5KD7TxuHxEiqdRRG1ngzo3UY24VhjJ6NHEyK/i8EQIpS2VBV81umL2OC4WIqWmJrM9S12WoqwxVVEv3g8flN+jFG432Sefq6gft
# DATA 0cnVVXhI98SRB8pkZkchj2qQfKMvqlhYq8FLf/0nQwYiLpnK3Wy45rmd+q+UHh0fjGrdgckjVWevLv0r3GtybbQEQN14c2p2Sjdt
# DATA BkooFU1/w8Z8JAwkLi2G7nbowrbg+cycGY8z7YNGf1SHo8HDU+9nlYX6ke2gZrm3ha5uxsONnd7Og91o0MTm9qpBBwuKRp3PESPu
# DATA gGN5tjuYMlR31HWDDN8uYus0/45gfAwVgpZiwymJulzpzdU20lwUvqJ/XbOYXSzSh1jHKtHeRkt6TeE9BRyN00unb+f2obFFah4x
# DATA ZujAP1gG5cwuMolyTNo5Ouj5N2DuQxowp2Rip+W3XE8W0EHeLJWdpNMtC442vGndeu1MHS2Tz7v4O92+uqoN+ofmuK0OCJKIYXut
# DATA RgKUkYuEck93gNdKBN0TPc9Gkat7EnlnT2EcskGuhNH7Ao5h/PofVs1+lVnyM1ZZR5SrCLzCHVRhPItcLrRD2TvM9wP0x67Ydbsu
# DATA bQCzRKdgYmIf6lKpZkwMNR92+320R0e3lJB2M60OYZcLfo6bq2CQEue1G8NvUD3bm2e0+s18cbH2Gvux8FCwMB4eP1Ngx/abQmjl
# DATA UnFsr+0eop6W1RUowwBxhTHDg4qdXndn3+i5CX3gsdtX/HmoxaOWGxGH9bk2TGGr5cguuvhOmn5kuH9+lNWcO+eQfdmYXjsZEy2N
# DATA Zgc9wXuRjHiSFdB3tTUetPwhF74V98sVbsnmImCsNXZHqCk9Tu7Egce9jpT1tuy7h0bqM2UjIU2J2hkqQtzbHfEEZt6S+hvzTHZB
# DATA w52VDd4acJcLh9WQrp+HTOkc8RVzbddYB5yJvdC+9PpCve/RMbbXYDA6okQlZn/VWApzQV2mb3VddzciqKuX5dDt3T8iFzoeHPJZ
# DATA MWhlx7CB+hVxk1dCORI/Z2JK4TAqARcSMlOpg47CGXEEBOUJuVQ+Ar6PlRAug1gKB1UJOJuQWXPbc70TKGb/C2qReKmiqFeeIW9f
# DATA aE+DWRoV+TfA6VI1+D6v6vnrMpYwSGrU7sKK3OVm3+VWCUtZXF9dPBnbR1tls8esbf+dHY0bcVfXR/QdTwF8WBHnJDIuqbe8Uzx3
# DATA AwVhbBuAtZeRb2PRCEx6uirGUBNTSU21xsSMI/U/u2kEF8t8q3XBSFTtKlUXTUlgOo8dvOuLwfsWYsq3VdhkXGsaRS0QD3iGLfgG
# DATA UAlSz4HjQugL3LkAyyPqZ6Hxgnq9kufeE3g5zITVR/ecIIb1+S8wkk0lkzcYs/zGQmEyBh/ZbEVoCp5jSeNCmKS2KZ2Su3yTfpqE
# DATA wogwDQzqrSLlOKkdmwsmOdxX+6dJ1h71usRjCS3O+Y7O2h2rugGhPQ5Bhm+PBcGxC5V3TzL46gS54/y43Rk8cPFmayHMgus3Wv+P
# DATA 9Bqtz/AZ1X3+T+kyOsee0wMQp1GzCJ7PaD3mMerCktrQJOJC6p6GmgoQdutqRGB3XXiDmJtWI4BuMGKFfZDEJ3nQBxms52d4iG0N
# DATA R1ugPnT7Y+or7hEvf1h/wgSYULzxovYgldhpxcp1oOJSNFHGeBQJyP2d9hO0gqq/dnK1/ZKfXWxX6PG9MNKLEPSIodtlGCKJoSzf
# DATA xSkAD+pCdJ1ig6d4h4RIQnZR+7EpbCqI1fqXBI6Q6x0vQUUAiwHEXM0AD8V1Q4qiOvHW+drCxCmGT5kCBOFGAD5xB+Dzfo0oPITD
# DATA 3kU9IYhCTy3h4YlYAruR4MKmYone/MaiZbzmSuakFSmlLdgKrinGK5u++omfYxhN2jPqEp08hdH0QvlDpuQO8TzKlRPfFJJ2ncC/
# DATA OG8c3H+fw9Pfq/i5r5kH84A06ZFBynWSfvgew/1O9rCiOcGMTINtjVA9EzYnlg3n9eTaJcyBQ/+Z4hhuYKPI5fvp85+qHLCf8ljh
# DATA gZu+llxw0HgTQclRuTMabi8riUpH0UjClBmSoQ4nAUuesEVlcXB1cfG8cOAeagf0SalECcXbmxIb1LuSsDdFM3DAL0f8iKM5NSoq
# DATA PVVxqgk74oWWXOs3oCbbaUJt09muKYfieiIVnk9zpbA50Za6lwwgHd9LViZQwk8HdrfppMqYSfOUA1fMrEFelJYloGGIgmWkaMQc
# DATA +dBequPn5C/eCk60WIE3peHl1zVJBukMufk8QVqTYHqvUyWVMhp5e4TKRsqZymjuVKlVF85+LVmnBGLILMBnOYG+kydYryOQ1kME
# DATA 7KBGhKMgj+5xLQ6zHvJbs7zb7bMQ50MFQfvPInH50pbPqyrE/3JQIoT6n98/X/NSfzb/pLjXvxViLOm/1ukf2G1O2nQn8ZV9wuLV
# DATA uufOIgSoFFNyeH/sgQhZbIsNU0AaDYYxcIfFKq1ONyfpt2Rh21u6TU1QBNNecbu4mW00e20viJsXrJiuiA1B+MnZJgSt8vfcQC9k
# DATA edA0iRsV5YqUCa74fwkzhBPEqeeFLqFiMv/kke9AanthUHArfmwS2xfxy7/QWhfqagvPUkl+yA0wGL3PoNWusnB+80lNqkANn0Fw
# DATA imoEpaSjDtQdkB6k9bTAl9/Kep/QzDGs0tPCJF+FHFO1aq65AgRUfLCnzdzyQPjSOeeFL4MW35k+tFXFbxiPVklNRj0ZWlPoZxon
# DATA 6uuoLPmxBUTNgStlX9E3PVm5M8UEzeuAzT5JLBXg7CmOqFIYVyMOyTtfLmcZbwFchjqK+rWNjhvXKSlFUDhYu2pMOWHquh7w5za0
# DATA MQqdH9J5/pkVOCMJIDxtKOkmnR5zC623178fOQb/M97wE1Y1Y25bbhLESLseRzNwRlBBJ22BBbDZIItqB3yg7Ez2T2Ya2lBkxYMJ
# DATA 8NyUBfPWcQVoJNrpzgiD7JbMf++mGx1gwtyKHfm7AUeG69gjrn88altIAbt751OyXzfcOx4l++7mYMRhN0P4wwAwkfv75p0tgohe
# DATA hv+lrp8rVSA3IXShn8M5O9HOUvErURxZHRepigtuwAgjaao9EaMAJTa7+SfdnwLKfqFb0PI3EXSUYn8TD4k9jJeaC9KwEDxdiFHq
# DATA CR3MDmsfxhjUVcwbRsRi9D7En2elg/lmsjx74hou8SvHQb7IH8P1wzgvBmabCsdWipFThvcKths+Dtjl0hQH0PKLAm95tDgCYhj2
# DATA LvbFNFTDwF3pRZEqozho3xBO5X+U/++Lwo7qTC0ugxvm3GZ97BfoYaDNhL969utKIhhrUbWnA+/0DUAHiu8yHXTXaasIf8+IXAPt
# DATA WVlwvkpU+5x4fZYLuHZdrzrlzWPrS0tWhe81vSvsE0EAuuRxOtafW3ahYKsoNp4x+UxXGi9wGGcCml7g+Mcvf4b5nrrTjd/KFF7V
# DATA UUSMBmNghNhvEQ5ZQ1WxCz84YBn+YJOrxZmRgCEv5IPz4rp3LWaEaCQK48isyKfFDEs5pr8J8awjhyUKjjkzcnmXbN81KzymmSLp
# DATA QyeZJuoRzJgKSu5FG7QRmyK1ozpLLwSJamyDP6QTPWYiG+/03gUGqOx3uHBqQOyWIetcMV4auj/qdlYrLpwQVBxTXJH5Vr684Nyf
# DATA XboEjyrJpUu6hvMwpXrFOY4OghZ8XYK+Dnvk538MVwizHPhXC/eby6rmhktVZdE2PMCTVVJPlPUzzx9wwnFG38trjF12nD0srSyX
# DATA F3RSBOK7Ynh93hewxTfvbO98d2t9u7W5tr393p2tm6T554a86Amr8N3t9S0KorBuS/3y5pvuK78WD1zw0LpnG/W6+tE4U904/xtD
# DATA vTv7jSurK8v14tq/s3Xn9k5r/fbN1s0776xtYPh+ejweD3OoG7eaWZF0c+32+i1TTL/xq9y++2Zr8+6btzZumMIOhzUZ9fKSs6pm
# DATA 5fFo7V5roJT11nsbN6Fna2/eWoferX9n7e4tXBpgPyZZOJB31ne2Nm6YuW53TrrkZKJe4IpFV3Z5tRzU9t76m2/dufO2bIjWW+tr
# DATA N6na6L4QTT0cVIxclM2sWWj3iPKGC7nnYXs8zkZ9CsD7AU78KKsRPHWGJ79MUXPN2qVXUpehU3kj5fMK9QKtkbV3PDIq3cNPJvum
# DATA vCT2azWSgMCoyg577aO8SVVOSWxL9V9uEsAq1BCSq8v0yiYO+IkQA0KAQFrAE0wRn/uZ8szjH0pallduACQlRlLwr36uJPz9cnpv
# DATA dK+PuK8vX8jfjwBLtcLjOrr3SJooUYqaG1ayS9mQ7AjUjn+wjVFYOsemM2yfokUbBodmiBr+jVatPLu6Wtu/uipWNjUtCg+KI40c
# DATA D+pIVjipm27a98sufI68231fGAbx0GrfyEbjzewET84PH4w3J/tAt98WqHroifUaf8Ib/OUj6bI77Lu47uwF6xgdSuZFJdk5HfKf
# DATA warYE/sZqvzEAZLAi1XuxUeUWYBVggZZ7hFCySBk7Efkafzxs6ekrGa9LUE4PY0nPJWdefiyZmyaZ7zfzu/1TYea6ZkgusKefhn2
# DATA 8Pb6re9s76yv3Wq9tbOzuU1fwpK+trq6skBVrd14B+pb23kLnqb1++1Rvdfdr2tJtt4+OMmqD7L90WAwThduf3fj9vdat9fgm7fW
# DATA tukbMkiOSKeek/GztT8BsV+s31eWlq/D7obzZZ0nEt/QjgOyW6fkRrgiiBouYjU7gH9GaZouwB7aTarbSaR3o0m/TrXV8sHB+8ne
# DATA dbQZMvwJPgCK2HzllRLc70kd5Yh6PxvXJ/3uQ31IX2IT0GGS/rccCcTLr7wiH76cfJDA1TRMqus/gpmhVnZre/j2lVdSqyHq/ElS
# DATA rc7uoOi6F+D/Zw+zg6Qu7lzElpGPZC0/Tqh8Uj1CWNDsZACCxeHh9XQBpmLPnkVcmRalFS/5QDRaKzcqec7P6KPmLClScJDK4b/e
# DATA dsDHo0FqIHEQIYMRceTboFl5HrpcB62q6ZffAfpHSb0IshJZX5DxJE4zPyUHEPT4eIRyesxHGs9DdXFJU1AFiSb1n7yP1ZMLw+Lg
# DATA 1StXKgl1xU2lfpKN2wh9ByNW37GrgxofnAe40EalAap+gdplDD1MkrH6GN0iELf4JRA0SQDHQjwNdhHtObG4vDzvoEWhgNa1R974
# DATA 4cGMGTg4hiZLNHhl5HzQ7o55CxArVlJRsN2TbDAZN5cXpWN4HdoxnE5GbULXAD7jHcI7Yt0YXAuddg9EVEspTZVoF0y8YEVNrSpg
# DATA XbUFEe21kfUO0ae4R+WooRg1LGgwVtS1e2LpKPBSKABYHb9JTzRmD9xa3UMUQLIpeQoJUQRK5nX0JTg4hgpqQ7jdtG7f1BKcJOzq
# DATA YvJtp4znofTtZrK0srT46vLcR8l2VQrvMd5Z21WDHqbjfCmrCupmrN4Y3xdR4WftQ2EIVe7xKv7vzXW4fJIb61s7G9/ZuLG2s05P
# DATA a5feoH9BUgjepRXVJHGe2876YTPBgH8TDicYjGjqLCOhMmM9HCrtB96DcBHUxKkpz3u1zfV3Wjjs1ngAQsMW/V3CToBgUS7XOt2j
# DATA LFdTQL0mthi/hPscfRoE3KclL+FWI+cBJPLWdJadGmqCOkascvIB1/fu+tbGd77f+t6VxdeA1MOUwSa/8RbIQ86XIKV0TyYnVgZy
# DATA /Hbn1rZEEeGf95dayxIg0+7AnsNNjMSgBrfWYIwuvyW8X4Q+MHU5RgsyEwgkg0Hxb+vK3BAr4bVRm4Af7zY8lNVxzEEH4TGEE1DT
# DATA COProy/SoF8qpUvLr9YW4f8tpZqzN+QMZqC0jPgdD0u1pYruVtXvMmYUb+fAWz4o8LPBTqhpfTBqD1vcoxJ8wTYM4J8U0WhqgRPr
# DATA BGZuMipSfpg7xtlr/AnSwWGWjWib7Xf77RHsgsHoRBh0vd/w2lEbt7gZNzMIA9N+iE7FDkQgOmVgCN1PVE4nG+0XtkuVyQXl/Pgo
# DATA LRe2poaQZ3gr9EqH6XfXd4AI4kmsL9WWUGB6C6apkZyp2TrHZzf00jaSgx76WaFkBf+HiS9JXCmXp83k8uIiEsMuKc65C0CE75eA
# DATA iVVGjvLu0h7u0dXFxemzxZcJgxc5kqGWVEXmuLMtAoctfGygD6YvfRjJLM8dd0z3JqLDgFs072XZsFRbNkFEbkFeUJe82XnkZTU/
# DATA JIj/PyQW+PBXnJMYBRwM8Nu5sUl+Uci3134IbCwBJAFhqnCT5bIkffmjJARAIvtzlfYlpLhoFvkdZ/1CdoXY3SrbghQnokQItEWW
# DATA jC4o76LzF7QpblaX8HwJG9AaHwxp95O/mfAbrd5gMERPMg4drCTI2LTQMoTXrxNPOEuvN+7lrXanM8rynH1ZUpQ0GrOlFqCrCdmy
# DATA WqirHBwMeiYSTw8onrDGVUDowo78HRksc9Py7Sy2SG+VQwoZxdVKzmKfnCu/7cAZxjKAqZi4nxAr8aV/u37tWLucKVUKZ+jHIhHt
# DATA xYYSgXEKYfMdprsNuBacpw57GMwDihrOFOvQWmfbWIfQ7ZIwi4fmImkUTA31Re+THsH+ofgsB+Yw5fxD9PhMGji/jiIpXn7ygJxi
# DATA 7Q6o8FTmDC5Qs/6Gr585G2Llt9YIqv1vUu7UkASAlJxa5Y8mbVJ2H4IAq+zxr+AbvHoMAS8nZ2dKcF1dXrqenGunCSiOp5K/+YdL
# DATA yQ/O7I6cQ3tvlBrsNFt+45VYRahGYC6dDzbNjxbS7CPv+A2EW8MwInBuri1OSaBC0pXEwz7V6rtHCWVGeYIJDJ0sQhI1+3PhsPlY
# DATA qHvWOhLtyfh4MOqOT635J5ZW92p1dYXNPoepmV19KFJLYtFzMcK14Z0Ak7dgbRh10q4t+jvGLkXHrqCI8DekmM5JlWGrKFZXV68v
# DATA wAItzGg91pxTP82DGW9h22dmT55TlQO2/iT/kPygfq/2IOv1qoQNxZovELZ6vax/lNVdnO5XVE/Zgg6E+czVn0gPnON5OsxIt1yH
# DATA 09LtWwW6eXsfQyBYcIOeWi/HyLiRY+Mrk1E3aa4urvJLOR96AHVr368sXkuUteRMb5nzV0bZjyYZ6htGXToXOPPmbDDkoafiu2w2
# DATA yuXE3SdnIeGhOQVap6+yPCE5obYs/67IykCRUUbeuMdAboF3fT/Tw56xZeBMe1vmzO9AwZ7wFx97YYvgkbsaanalbtN/68sWmhUK
# DATA vh6OuvfhtfvtjOnBtVueOR+47eqTfFSH6RtlzFLUj8cnPX4P6z6gYB7zSYYsZYvw72EfJXX4T836oNNpHYOUA5P6veoNlpyrqAev
# DATA 3mFzGHAgeb97eJi0ew/ap3nw1RbiOI6yUXVz0OsenKICsnswlgCj6oPjrF89GA3yXJ441eh9/IN/SOoPcQLQib9un7ODXhcxREAg
# DATA a+0POqesvVg0R+VoNDxosTqBRTg4B4u59x6Fimnvkbumv+DoTGPgqIvEwMWPI4zi3r1a6Y2XLJJCV1Mn659i+OX1+An2zjv+p86n
# DATA Xg4snteFBTZ6bmy+e7V1e33nvTtbb+OdprvY6g7vX21laFvNU7vwjTu3v7PxXTQsU9tpB3YnOZ2m+6Nuh1H5sj6RI6hiFV4IY2w9
# DATA xezrxEjbVbQGQ8p+dWa7/vWzMbrE1Lju2hEcFVhx0mWqitJ+e5yeS1Ua+OfM9afDslUZDXyyhB+4Ga9ovCIPKL9T27iPKauw/52K
# DATA 8te1wy7m8CyVoViOnjbgsnrLfpEF0K2qUIAjx4zDxub9qw1OrsZhDsqW9JSzJFPqakniIvkHtLc1O555LqDQg8g2QQdU6YgVM4vK
# DATA bY6AUC93w2/3PMCqwVB5i6rvWf1q74hI8tlSrDRuPNmCnLdJfpAjmlPe3p4a4ciAWtr/m/LtVfMt7uVI0YfIXbZ7PAL3HeV/pnex
# DATA Jr3xzXYXtbc3D34pjVUs8x142M48ZhU+Zlw3/vUn1K6nEAhxDuwExiKz9+VELR39GZ0ZFS1EKbOdWVI5qqTA5SRtoU4h3IScrWp2
# DATA sWiog5yxp5QMhGe8Kufn6Wzx1dZnFUS0P9EhukWYfbH0GDq9YVF6DDw134QP8mwkN6dV2Qq0s3z/ZXJJIxJb5DTLk2/X4UlDniTE
# DATA 82wpjRDJqCDsRPzkn5BWCi3xz38sAFQEUTXLhRZEyTZ6lPpYv5qulwuyZ6sPoy6CVq3sD0kypOUHqQo45FF/ZQmdpiao6ry4lVRu
# DATA pJTbOvdDhqI9926ji9xIYmQMk+iaID536qJbJD/ND8Yh0LI8Dq6QiOsmlyz00zQNUCZzilIPE5mrnBZSOnCjRU8WL6AX9sc9It/3
# DATA KNDtXq12+V5NyXNCeslPinRK45HCwEcquZjGNMiha5Z0R/lmlacdLz5BshKSAUmPPvQupzxxfuJh7YuuEIHsjEfBUdL9VcyAta1D
# DATA dzJrNvEIYLhjQLnjivXgyIZMyNk5QQ6pfuQW7CEtu7yJOS53lU7FuQTVc1jExfArdc0WfX30oDW9gvBMqvKIhzWmba8r/3ayGMkc
# DATA 7PfBfBj0DiqIz+wFzvrvTX8KY/DUdRrjjXh6ds3Eoq8uGtiWKrrmKZ/ZM2p96Q81rEFtSHZE1+s0ZVsaQhqdM3UvOEKA+sTIAEH7
# DATA MZ6aIDzUsBrJIrqKWAOFJ+cLjlN0hKkXR2rVzoxrPfSS1CcWgwkizNRCZN/GG4vuKOakMNkzbKtHZAAg6xEpR4GL+ohtTQQZSAgu
# DATA 6iaPkaww982uuadxOlXHForunNjqhYOueNJgIEWXrfDV6YKWdl/CK8SZrvh3pQImRLg9IrpW8FvIPtbYn9e5LfSop62xrK3TcdMB
# DATA tc9YMG546bk5EsVjmRyH+1Bkx8Quve7R8ViJBhW5rlqo3mpKMDw578FzcuDD7+rYAwzMYBc5AnxQhbPxgTjW1fmtACvJVGAHBpPx
# DATA cDIutUdHEwwZsAPBAz8CCUDicDz5URtN+uZrBDgbwiizFtcrVkZU9ao/xaVg6YrlquwbgK3qd7j8+sMhZgyfwZuZU4VW2Z+7HDMf
# DATA NBSRdHfR4cSFyJMx0UqhnfwbbE8lxpE283EHxllDReGwVF7QC8R7oERy9mEbI6SRiwoSt1pbJaknujT8DcV93tfF/JwyxniELbdF
# DATA QzMNgfxZE7fycIwamoi9m9xRCj8ZDjR12EfFKgo+lWoXaUTa7jHwpFw75ahGKcIRUvrHH7MN/9mT62pkzPU5+TONKPugPeqwfkh6
# DATA rFo379SBhwUlA7jlNy7nbTftDsm594f0X9JLUHGKBTwePLCHozz7dH279BdNBP+FlI9fUpqUifL+62T3xcnSeki5z6D6CQIR5uIQ
# DATA qH85OBJcaaF6zp68os0ig+CqLIWA13HL2qiXtsnvdmkYe/4mLs4uW2v8TRXzIS1dwZRWur4XF+x+n9Dd/DF5aPwj8nbPP4oOTGkK
# DATA 5tzKRR0q2KlhJ2Dap3TDWnPtT1HmAzNqw8y8xlvD2tOscGMRLRxD+wDpdAu+5QEsp8UzurVWpTyqHz7/KaH+fuwrOPoZa/tIWqyF
# DATA tEQ31lw2AthnyU26zqw+z3doE/GxryTizUfTAMeQr8fUgvfC81hFB7E28q/p2Vltm6xONXH3Oz9HNLDS8rUKMqiL5SA0yY+YtxuR
# DATA 0OSgPTjyozHXW0lWVlAQt4mYlctL7fcf3H+jdK9zuXyvZv8DtQmFkQGH+SW4Lsxw42Zwo+e1I9g0Q+SW0LdL5qpolauUT5p1h/7y
# DATA yjqtoykuS5avXUZfJgUmtVxbWaktXTbKeYt3id1L4v3vEFL7E+tqcYYrTA9rBIdXx3gCc9Z2k5a8ePtK9/VHwYm8ntxe25E991vc
# DATA 56gSIO8t5gDgl2LJiOmasj0jnT0EZucBXCtVld+JaXT/UIYQP7fFw1EfJlJfoG38XA0BHj5xFSFPNHz5hQ6dOIhFkaamKKv1t3jP
# DATA 6cvSHCDhqfHPXh45q7fRvn2OGPSk1UI31dwCnRItNDUQtfnErupo691+jr6iKed8gCvahnLQ4CuuZr8g20mR8UhszXMYjm6y4WiG
# DATA uWidpD/cEa7FZ7axSH/p25nCohtTDUIXycAiP16gGrVMVE3BHvv/skFpCidTaBJwTDzsr/qE4vQe49Gl4k/xxtZwHC8ArHw9caq3
# DATA CIO2Pai0FwxUj/iESgD2M8rhFJvcn/GsZjQlAmiBUUJoSBHBHNjyyXiAs8d37ODwMC0wNBMpRI7vS/IUgSu0r2YBvqLQRqKGnyAf
# DATA guGNH9uY85+Rk1skUtGDEYqBC0uIi5NZupJcmp58a3evbMX60JjxcsABNkLJaz6XAHFt8DG6o9GwEY1F/LsX6If2So5Up9QEN+ws
# DATA BxGXca1G0IGrleTt7JSdyDGWgHx/HPdGM4n9NBYnGzaJTt2ljKt0LTAZtxh+IjDWRrb+KWyyT8nMoGfyelKMdB4/UYzsqtNk8py3
# DATA c45T+Ub6mNqA9/1xSZpDpj1Zg/PTmA6HxwZmzy75/GfoMMthPKekDIEuBrso7pPCJOUQyNtxKQY0qk3pGmlNh5ikOtqlma4sLi6y
# DATA 2f3haVMjL1GMH3u5U2kf6qIAp817TI740MIStUBnAUh/ixAQlL89BwTrp3wS6CE531IAZqqdsVP7HVe/urqinnb7+4NJvyMvrvGb
# DATA S/Ynvre/jmWMu/x3D72uGDJrd8mOX4yHZuL+fSw7Q0LoDPV1Q8vsUEynfcd5v+RmfWVIHzIPOd19qTmjc78mbyKKUefcD5YPMmnd
# DATA MS2E55Y859Xgm/Ix68TsoTqL8eccatQf+5saSiHgkttnL/ZVWwms4xdZscIuRSIVTXamzyh92hPWqvxZumu6ptFqdikOJZaoSWKg
# DATA /PMbOblhVhzM6MRNcEqnlajbvcSmPP9Zsra5UXHW5ymiYzCq6aPke6P2qQFu+EoSOUlQCsE2WNCk009hFF2hIAvcnCE0IpOa/AWW
# DATA aK33o3Mw7cVPdNBzpP/h0bq2OLW3prNQcJ6OFcQ8zLnReMMXbjw9Mk61YCGuzI5h+gtPfi159s9+siXHd0ziOnCn6uNYs7J9uXdl
# DATA JM23jwiscq9Qq5hpDYS+1trNdzZuu7gv89E7k78lwuAbcOwA58HDuy7G2y4GzukNjo5YJ3Fm+SajfoIhlFGmGSrs2zOQIR5W0Q0c
# DATA C60sEvwLPqKi8OhKKj7WqBccqFTnQMNG6CGVTvo9lA7z8WA4zDqkXeHmMfUo/xUgMBW6KKv8CoJI2bGhhM+Daia97klXHKb7A+nv
# DATA WZoPDrFnS4ur1668ehU6dNwedcyD8/Pz+RCiQb5Qzk48dOECm8ILZv37jD1PiNtmSesJxsreT8t7Uf0uhXM2d514NwksahAnGf/s
# DATA /qA3OcGMAYK+WeUAaHatR2d6A8rJqP55ow6rXIdR1OVBQc2dDAPw8tag37RBIzv74one7xA4HqWVlyy0x3BAx8en6bmDJ8lgoLM/
# DATA Oo92g18fHGfAWp6lY9hhiL6c3njnZnX7rfVbt0gJPhn1kuphvk3RHY16Hf3+e8iU49Qt1bkOyrlBNgGYE/J1XySFn1iQaVPnDIU5
# DATA HnUJ5fkqc6CjcWuYjbqDDp+F3AbGDGlKgEqJGEtDDPhj7MJUExDLBoVYJAgBFd9aGgCusfRaDVn+F9xk7NlxfELxHc30ytLyyT7X
# DATA piD+YI53/g6HeXfnBq6j2V+qhyZqw0J/ndLcPAs4PGp1c1S6nybVu8krr5w5OHrnSbXjPLz55nmwmCuz1nJ58bzsROjlBXPNJ0YO
# DATA TuO12nJtudruDbv97G8YCKDRzhZX21cWl1eya52DzsHh1XaWvbp6ZXX5oL1yLVvKrgA9eW2/3bl27Vr26v7y4f5rrx0sryzvX21f
# DATA XdlfXkJT2bzntmhixRpjfU82JTH+wLHDv/gXR9KiaYUhvPgp0PKT7AT2THVIEUX8LoMjOdZGJAzS4X7hb69r8g/F6fjF4bTQhfHq
# DATA q6/yK6Ru+Ndi4YCKt4mBFq4e9AjotprP0Z8hXjZ/2i6xEMgtEgilYEodEkdEUR2QKPGjfx2Neyjme5679ntm4IohFIu/pBhbFcXu
# DATA vwiczyKfNhVLgY5RwWuEFL62WMHQ2PNCRGfFG9qCAxvH2fn1C2GfNN5bTGygh5q/Y0g3h/96yrxiGsX7zXdthOPAWX8vTgvCNQp3
# DATA L3MtzbNLl/jbXcXH0N4rDBtoxGIGIlfgFEpvf6+oPnKGh5xDyHkfO3cxliNYYeQ+lqLHNs4gvNhFP/30kzRDyHVpnHqkhxkasV+W
# DATA 69+MB/teVyFFwge8XK4hwlxp1Hxd+UplD7vj0qg2eP+NxcZSuVw7IJt4qeyVgFdF9MuhMldmUZml5QhjsewyFnJDIO3BI465o7zc
# DATA uorgWATSUGvN3J17DmkP2QmX9ZGNgrPCbwtOBb9tLNeWlmqvydUYcBHfvXNz/c2738WBnUx64y7a1REmZBG5Ctl56TUMQMfeAvlo
# DATA sFJR/VmfdIbT2Io4FxyckRvYVc4QQ7h75MJI/a/rVwjGV5EZqeKkNur4X/NMfDLr/K9tjbAaV4m8zqyKKOOXV42fBUwHSJ5xoJbJ
# DATA epLYmcPUn7jW3CDmjeO/LCdmTFPCEClqCSOrzjr53T3LHYTSc1inOJI02ClER3JumcgOTGqmeGu9OA8rvHTT4aO1JsZI9jLGypTN
# DATA AcyD2hbRSOS0kgTfgPCaOx8Njur5ZIirQ0j6sS6HlBvtUXWcB8V9xbohZK/g64PBKNMpGmKf4zq6pfbirA0pQ3ENY/toL1B2+dpT
# DATA ugsYtsd6Xw6lILVv9xS4SzAyguIrXpJxL8ezWnTBW2BGRZSL3jaWaitLQLwM6Yrtz4VpbHcMbHXaTmNMIvasNnSIYQXIX61TF787
# DATA KkQUaTrpe8G5u2its4/IBSt88OCBqjCGr4B93IvERPhK1kggWnQfRHZdMcSrDyOmaald44sS7vM/R5Ys09fZebKCRFnhtozkVEce
# DATA 0kulhb/8qv1UWZT5KJIniydReDhB6GzYdMSvmJQpuqCNwxPNOsLWZcl+8vCU5+Lhadhdzr/VSJSxJB086Gcdq6fkTqEWqzynMlAc
# DATA C2yu+e6ol4cphqYC4F9ILLSThp45LW9S2LG4PLhveOwBcz/t8DoV7CBAyl2E2OV9OIE/a/if1VK57EVkRZOZq8M3VQorR7gOZ7w2
# DATA wG3TtWSwuUuB1zZZ++0YxMpcZIMNYl4px0w2w8DTiA0Xi70FpbakEG0BxxnOvT/ZADvdGuOYYpV5rFzYvAvLi+3HbDGxXB12kjmd
# DATA 1cNOd4QoPCUTJyKfk7oFpZgcgThLnA4Rz+LfvrfTcjJe4I+t9Zsb/BelebATNeDfKv9CWianJAnjPnOTYUC5mxtb6zd21K8gmUUl
# DATA lo0CH5qsOPDLSWLj5mBS4CeoROu0IloYdk66oCcZpSwwBa30oIGLlXa9IUecSAeAmSHdCzLQkrahjy6rve7fZwjH2+4shG5WbC5u
# DATA mo/QzaZTmgaMTFy4ij5u9/wEBNJd3bQyTsOUcGNEm/VopqByFsyBuPahUqAFrAbK0y0vX5KbBDFX+Y4bMX85tHVHaZOkG4xMdHPm
# DATA LrDiAaQTbl69RujC+yL5Ey0H6AvlUFSm/gt4yfq+cjp7mAqEjQJuRINhD4DGUe6KghxqKrW6j80xNana3LmzEJENY/z8VD8VL8HO
# DATA uT7EToL2gMs4s2nI+UIxqoBKlxUN0e/OorB8MaikXXoGDUlU4+KS3Cqsmy7KuT+cmD7b0VtFYYdU0iQue6mZTL2oC9mGIPGjddmF
# DATA HcR+REqXLwhTwFpmnVjcBA/8kmMR/iixCF+SK/GH0chnCj6ksaNokujAQ+VefEI5Guwdt5/BygO9bR+OkZ9s93qDB6ETngKAjpEQ
# DATA GyZr0OugGPrA29bcSNlRrpWoRe3RMK0FG9qWVzd7IGmAg9V38KpjlQUuEf+Xdh2FyRQU2jmmupFEGrdzJ+Emh/loLMx9ZoIjNmOT
# DATA zztnkcx9sU2I0Bg9QUB4qaknOX4G/9TJc2JiSYIlZ3BO6nQA7DmwBlmntFs64ZVGp2UM55af24PJ6MB+cDPDYAui59bTrfdSSQtO
# DATA kW2SofYdag4oKLmMq43LcnRO+7ele8R/mB0sv63Ni3M5GvQwB2q63+13RNdFLMkgr8lCS3/W37m9duPu9k5r684douHkxqB1EdBb
# DATA 4yJD6hCuHIeUkpVQF62qV+KlbrlQcX/kojMjEy8hfkvYA2qcNgSAeqagyeUDrv5byR2MbRsfZ/B/owzvCeXUMuy1+yCKimpAWjxp
# DATA nyb7GSJAZp1asn4/A4FdJcuUCqkkBci397s9QiiR7HmcB4vPOym24M4g+yFSWwL3Gg+EpnUxPGlBZRxl9yBeoz81J7HKUi/1Yk4Z
# DATA 44alGqPDGNK7qanKKS4Dho4rQUK7mfqQEOiS1mqqCjClI8U34d4zT1f27Fim+UkAf728p/YPyRggWeyst1hmubO1sb49Z305HVPl
# DATA B8ZVL3mKsVHWg2N7nzJQU3FzAmrqXWs84AOl8qubMsSpBx9289Zc37rMvZOhTnqFa4s+puoBJdTM6dJf5hByN+D6njGVVknhRgei
# DATA utuuHiIA9dnKMkZfu7UhAILU5TxeIvYtvgK7aqH2wrUITzH90vvW2kVM6AM6ECPvaORG7DQCYSfjdyH0imvhu83H9x2xf6Jc/yZs
# DATA VlgLMijeaA/XOh356+ZoQAgAm6Pu/W4vQze5PecK9TgUw+2R131Yl3eYgM7YF43itxvJGeVJaQ/LtclwmI1o8+HUYXxH9yHUvLbZ
# DATA UknH20NqzROBMONEQGh0rmS4a1yAMlwE7A1fONIv/MdcNvTLumoiiYXViBVfJBU1dfXJB8DyGxvT+fyUwG6CprK4jeqF24D6eZgz
# DATA 5w52qEXJiwtG/ZND/sRU0NDcMjLI8VNmcHALDAcNMi6gUC82hDRi/cLUpJaVLFowtHM18Pq3fluItnDXcpotIi6hCsEK81GgNnM7
# DATA 5Uo8vH6vM6nhLraq8euptfsHx5FsiBjf4mRDSubJvvb8E8lWya7G5FvjhiWIaqN0QUVEeU6dA16F2IIDaCSwg0rQp0ZmjhfxQD6C
# DATA 3YeRFp9a0SDKmzoAo3yqHuIMfA3yn01aNWfqjdtmagUl56DXZsVBRENBlg7+UpmW7E8tUaXUMax1qOKiXOl2CSISCFxjPcTNMm6P
# DATA jjjTKf9lq1ytorURg+Ckdbav1Wnd5vOf4K6bqqwWpHWp8FD3opjDsXRioqqBov41KZU0Eye3uCOLBCBDel754/IM7ZPiq/Gefjgu
# DATA 8U3uso96pd1oRuGsCbyTVoUeCNgNtc34CdIPF5ROc27Svux8EbscmdYuQCA6jMrA20pQU+i7Rpw3LNlny2xGdVS5nHt6BQtYXnn2
# DATA Tp1kzU34zp84z5QUOS09cFF925GpKMXm4iXvQ5ZkyQ+RZ8BSWMS2ulMnQXqIEyyLfUot77QBci8HDcdBjguVTAURqr8Xpi9ClTQ1
# DATA 49tU9tJCIOKoPdoogMkNNqs5J5FtWy7Gy7OUq5HTiDuTGWdV1178jE+dN3T2fP4hXFuPVSIzZI05fuwrwmD3J4qvBCH7dKVRciPh
# DATA peH/ePq8rpVNGodmYpu8S2lcysA6bKNm7TiTVLa4i0iFrK8NstHL37vpRoc8Pada6ikzKz/HP8tk8R+yL+CueOgZ0lrRbHmcwIaK
# DATA 5YMBZiMk4X03QuamXHi4mRQtbtp0zl386OVTUBodz9UN5HgPqV7OoNuavAn2HE6GNdKCC9lGC3XuZWV5PmOy0kiUrknRZF4XoYjo
# DATA t8l7qCEjtkg7boVdtXJ7pmJdkVo/U4dV9bmD2oh1AVMKZztHNN1Oto37cKc92ugfDvCGQ9e4mvy28BVbZKfOQAyVDLYlNBhXEszn
# DATA CfKvDbc4GLdRuQYdoUy5UgJ61zLJLFQtrf3TMc3YIi4dVlnDGBEXrlweJq8nS4vLq5cuLdO+oGbg0dXkknoeIwE4RtFxSU9Mkl+0
# DATA DWadnNRjefswSyiEy87NxF/UCnuO6TGxIwbnEBPBYM6Rh4UTRAMK51MV9Bk28vIDymAq1iW9Ro/6k96gf/TNNKwqL2o8H7ZHeVbY
# DATA tiRap0IJZ0OB24Xt0yC/k/KYdJxmuU66RyPFk7EYRV49B2NLkmpJS+jTl7VPKvoo4Oq0aDmby3qDrKBBA9Ox8IulRfif9PHll19+
# DATA Eycm4cQ3rHvtDY66B7DLaLOw9Js8GHUJYqnbHw9o4xBgA0JI3MdOQzeyGlS24HCbJHjZV606JAdEK5vJ4oLOK6rO4ABOeQn/Guz/
# DATA sKmGx56Cow9SGmkXzmjTP8QEDSLT4qkvM5VwNXjNNA77crmZLLloqW1O/cwaQaqiRjI467x8JQTX8ro90Xhcw69BSm3vgxw7GWcs
# DATA qqa1WkrZYNtB9kuzg+726aD2w1NNAKII44QNczfSKMqx9KKbs5CsGBP9mFHbEj1h8Eg2d3lKr/Qm7scIDtYT9kbq55zNjAZuP3rd
# DATA 2sVJlfdMUQ8sMhdQNX2QEgqsdbvhSH3qtsU8gzifpUusPI1Noy24edrbqKA0lSRn+UF7iBQAtlonKo25UyaLFzU1W1M4DR79bl8z
# DATA 8YZTG7ZPETTNo0TSywgUmD0JboL5xUVESEEeNRcMlEi6+ZlaPaYTcCatQRUtX42b+1P6gdft8WTc7WHGg/dbk7x9lKnVrB2i/ejb
# DATA zg69nFxdLbp+LXQqOB2Hh90DzPWFqfHeJyILbNYJw157B9qm+1H5U93Kch3QeeVehaPhbyRzwAU2pMpsDl+ewPk3YLjqf99K1h8e
# DATA 9CY5FcZE1HiAhqPsPs500pmwt4o6+zl7VSEnqi4QdstaiCS3xi5XnJWluyB9uJ8ScWdAv8bUzXhwDBugROtvnQny9vvrZHGwtLTE
# DATA ppTFwdXFSCIDNtwxa1+09Uzyb106ft72e5gU17IWtUFG7KKFRj6rJFevXFm5WpDLWegN1VKcorlwJR/AjI1Hkz6uRqcgRzXPaA2X
# DATA JitRQ/FyZlqqTTIyFZSV+g5hfxyXIq/z2mF+2j8oqXIwif2BAv3UIFFwg2lHkOFpjOux9Mdq2zi0F/5mT3ILuRWtNcZrDN1OUAiV
# DATA g4LiE6V8rYrHeRQrfZP2I1aOpnPE+27abzc21+l5Nhr5z4X76Z4QVgSapNtoViJ49FFpCUM6VfH3u72eVbymwVO1dys/J8lQJpnw
# DATA wKCINhA6vogBEPwUftKFM684ehLLrXCd/sGjD7sMt+Bk5KujpEvyMgZET0O1tokHpU6Jz63XnW77qD+Ao36QMzCpKgxN8eFaurpy
# DATA bbVc62SUIj2djA+r1zDyCbuSA/vIyX3TaItYid+iDjlQ5R60u+OSgsBftuiH0EqM17oxmPSYszoEwZdZZSQWxOPZYzD6Ru+Nk2WI
# DATA pjHwK0K+jZucE+4uvdHuk9ABl07vlA6Wdfdc184O1hEBok5R7h0FUkd9CaUlvdFR69TLgNps8gM5KcrrGcMGrFGK7g0b7dmblTb3
# DATA Aera7L1hofsPB7hr4ndbwc6yXwVrKP7H/fYwPx7Yh4K0pND/Sb/pJkzgfBpcqFlAo2zgtbGnyvCNE+JhspYIfovaFift90Fe5AsT
# DATA gWMoBzyzbvswbxjdStvhRxNgl6Cug6w7RPcZqe9gcJyRslCNrZZswdwR6NP7WTZkVjmy8r32KfwXyPBgQqlUeCQMmEsKZkwaYRNX
# DATA A6arBqp0d3t7FXYpFiZs3vwS6nCZTjnYvrozQiw0eq/4FVnqt42OwNH6PUtsN2LRleNU2ya5rUm/TzxQYDz7dw1prtHNv0JVaqH6
# DATA +WvHTihYSpY6ltLFiO71kyKEIh6E7TnuGUVFB2sVJmXonrYV4k+UWyRFMwt89FDYaOPW9ZKtyxXt/Ys5kWD1nu3bwhT8gjAGFMhW
# DATA 1MrqzfGjaQr+1MxERCbQUoDljGanTCs6qS6fAVOMH+wqXSTscppyfuiqxV2WfKq3klH84uSLQrbArYbr24t6ExTO6h8pv8PP55g+
# DATA o8cJJtFyDsdp6ki2WYtoOucs4NFcJTXWUJix5VuC5J7mRmTud4YgppNEhQLFpJsfEx1M2vs5UrtedtSmlM0YZONWZrYzXWjMWtUR
# DATA PgUvU/iTpDRhWfJacjvDvNz5A/LlIWoJwj66ePjy1pRbX9vlaaDMaVhGtdjrQi/Wfw1z1jhG+afRxbVsOtfZGQoBO78ie5nA1VLS
# DATA XYKU/nAG0n1cg6dOESmj0JdK6SMvyR4aHfUG+6X0Ulr2dizq8pDDwjwAPVyzUiDMqrQCDsnCeSupN9rtw81AUJ42kVPzhRCa9h+T
# DATA 5/9I3hF/QGeIx+G8Po0dmikqRa3VwEHDWnPeb2uEooJjCbVIw0jqW9sUYCl6Cwf8mylmPt4Rj5//7PlPlZkw5vhCe4w2BTlLuwTZ
# DATA mwAakCeLB4ulZmGqdI6eRdqnIEZjp1BvMt06ZJoM/rP8mcoV4iwtR+VRpgBcR5mGBJBkXDW6URz7oIo6Rl4l+o1zZpinQ1kKD46g
# DATA p1vBa6hc6Q4mOfbLegyUDNUqp8GJItYQOYaSqdn2SeD3cR0xv5vT9Y4LtySDFf+SLsMjNky6SrvuUZaPvbIM8hUpXZAnSLEWV1fP
# DATA SaDAKqcfdO8mJDh9RfcIFpMBMDnxLpDXL9lrFC3fnwph1Vi5v0T4y2C7o5OgNRkUSEnx9oSMV4d39YejNoF+RR5XVaKoc5YJ1arx
# DATA /HCGYtq4+5N+p4d4jHO7Rtq9emn21q+jSoSntHBG/9mblidqUr7mvCPMzj5VmaYfc6I165ZCFw7yJcAJdfm8Z48oBQFW8xN6ppbB
# DATA wh9FwE+q6DE6pZlk8pL24LGb+MTpYHyDqRMqW8miw3Bq8K8Wb1GvHLPHU6fqX+dKMefMza90thYYNKVvgBdCf+UysjehzsA2yGs6
# DATA lKxv5/pEsZL0ccCnEUfSxcS2lmIaXZWT4eAByn2DPMe4MWStDtojNkv0swdWZSwkWE6XyeZkvwcsGLE8D44H0IISN5XpsN0/TUT3
# DATA glEHNUujw7V0GXLZQnxH1hcTKdDGtRkL4uoNMxHcK5YLhP2ZROlYDVIevqa4V1NUX4M0m/Sn+M6j7gLTPGVsMmj4FggKZSItF0w/
# DATA 6QaxvQr+utPaunnn9q3vJx/wL8W56we373znzq1bd95zt+Q4Rny12tQ06WUu9pUo1pes07K/ZH0H6XxbIOmD9FySS0cQ+RuBJPkn
# DATA hQeJwXzYG5yecCRpURS0981Je/Q+Cf7plqo4+X8+/DUxIiqxvfHpx7Om2DU4YPf6AqoksEcqJNlIfFba0WKnWZ1+1DUp6wTbdnZT
# DATA 1RQ7wriroeLBKWG3uSP9xA74WjmXESeED3yixbs19L/je5gml2PDC9Ht8lq7w3hAfEDMIbJM05xu2qxbnQqZzCUl552ASMXSf4Wt
# DATA xr4U1GRM+ER+VbT4sLOe/Qu5nuFqc6qJj9kFLQwhxsL/A3YA4kb/REk31u2ivrPb97O/EbaJZA8TL7oG5l7YTRP6OiBIdjcU9sve
# DATA XqxWuA7c9ORwW31N/nmfWAGH0xtjMqYntLznpHvUz60weJrPy2gLSezQL5RniHNnddRXpLaSAVf1OXpy3cPnp4sI10tJieocUlpk
# DATA SkaG135NrChW6zgD9CGdYPFLRJB762arJSopAN2SUOpLykr5ISt8FHrlo7BdRLl8AgQ8T6q9dgCSJK7uf4SCnyKXAI3LJzSWSmL8
# DATA JSnFCXaOEp1gcChBXUoI0WPaTjgLTxKVTe7Z01rYYMp70eCv629QpnoqlXJOukdmR7O/Ip4JhSdYDsfyf1Jama8IuP1nXvwBecFC
# DATA lWGFDKQW1oadfMLb0o9lgM0Z1jPKjkDcQfkhPmg+rVgF+doedKKHDh4mrD5WSAXJkGKsyNYotB6P1gRWtGpAgeIHfy8Sy2WQCCsR
# DATA 6E6N2FgdtvP8wWDUqY0fEpCjBR1WUShfFQbmqsgsVkSYwz8QX8uN+3KJG/v8hCKiPh0aJssJhg+IJNVjBT0w0yX8hhjty24IN1J0
# DATA 1TCLr4WKFC8LY4aauG7/qCkmtLLjhkqE2detcCoh0jOAdGBnQccD/p2NW+vbOMMBs2uGa10uEesIGd3JTO0OmY21MhvutaIbxXUC
# DATA doC8e0o06eQve08J4t1+J3s44855/rMKUp0fJ8YlXZMtSrwRI+RpumcnMJU9TNuTkS4U2KpjEQIxo2Pccc2BQ3dqUwuma/KUCRQN
# DATA il9bIoyyFpoXevE9yyE1k3EcDiku+BNPZKKpQoLu9IRX0VThsHVFqFdw1mGeHxG88COHdzObgpiZgnrL7iIX5nGl61Td5VQzM2NO
# DATA VhfThgUtpO5zDsDf8/mw2b0r5onCCcXp+Dd3F+GVNvdMCIinp4Y7Is9ub3A2OXynwOuIKMhRNqvHv+Hrmfb8P0WAphvCyBxlc+2J
# DATA 6fvCQrT2JiZoYN7N4W+QoInIXuHGPI7PnHQ5wYZdC+7OegDxAldzTYRaOdXl3cbKsnuzzDzDYUwWr3/0OMsC846Y9BVAQiedVam1
# DATA AYJxXGC559nv8WXlnR6rc66jbkZdeMitIVrgznXiXW0e7o+swfLvik8kUdOHpJ2ioSX00ROVD/DZ05BnVK18O6zx9TobtQTTuHqp
# DATA Lmw07lMK8HF5y2gOwmdPK6iN0ro7/urps89Zs89S05OoVi7sLDJCMh+/m4MfZTxu2f1KiJ/GeHKybUL00NP+iBvBqfxUSv5Bx6E6
# DATA +X1CNvc3lsDxRCSYx9C3zyhvFg6c0yWJCEGSiJklEQiVDR/YfqXdjGrvgE1Q4APPf6xkIbG9k9pQ8ylWXk7hYRStiHMvtDEN98Kq
# DATA HMJHk1NLDtsjchY9or9ra6OjCTa1SW+0JghObLPVAh681SpbX6KI3mrLJ6V0MMxGKszo4HiAepGm4LMiRiPxwqgsHEgyjPGo3c8x
# DATA oTNBhCKPUxV2m76x/2YAUfhFgQQquXp7RGw1uYxUJWC9akOTMfg6AVvh30cMv87ELaU0Q/lxlY+SZGnvHp5aDxyShTChwUNJ/hA8
# DATA l85z1ybDI5XdFxGJu+OqlRoeEzOhVt16pMDjq1YKajRWWV4T1KCoTr3HyhXL9rEYiSuPromnGxuqSgfsySp4LZ2Pv1Tj4LfOZIwR
# DATA oVSvpQHFMeuusiuzilE5Q0R3WbWq4nWvFxVQAZWFBZQL0tRmjMxob2ePFy9uw4KRnNaKxvcr7uwJ4a8WvueFL34vG4uzg03tCya/
# DATA yKfUNBIHJwyCHB3lTVSqTx0b7LRpHePwVLMahSWtM111orULyptzI9ayZjqjp7QL4bMq4a/Ah22yqjVT2tQtzsQ9tUmCoR786XUg
# DATA oGz1hFFlzLYrSry6Zw0x97IgzmxFMv/oCjDLQ/Ei0HeCxRt8Smln52xWoeW+6AzhZVJVgL8vUAnTbHdzFI7aHyjle5tOniKXxpzb
# DATA 0PmUz/18vXR566DLS4sziRBdr2a/qZTIKSmFJF2TrpHfzl6pC800ptQqfoumNSN4is++lKV/sHRu0F7wV01zJAYwlK+aAvcL+sgC
# DATA jzVRzRpvxMtjb32mgpTFPkYPEesQo/YoPX3ZU05Zn2lzmo9eTk1tYJcRM3pz7fb6rdbG5rtXW7fXd967s/W2gmzyA69jyeYFGUWI
# DATA o8GOiXbL8iwpeznAKWF4kmF6udxhpVmKKqUEbUP6bvIHszBc7eEwPDyZ7JV2/Al6jymk8fgiWuykWUR0025pMPC85C/m9CqF6Wi4
# DATA 86DMnX5dlSRY8zl6bDE9jXBrBTX6uUDicDd+1/z1toxq7f0eKesQWWI+TDBCHjPwV0AK1m7dcrHCHIOmyqNIojEjgdivhwb6jNzx
# DATA ffh1fVxwyri/JjO09D+aEclBF3A6oXHtzSii6Uk4B2QHwcAoCSSObtooO4zmJggN880mulrEckvOSQ3cRXTmTs7kKewIigGRUny6
# DATA +oN0+ua0JSAzvfyghS8zjsyoGcyMqfX5YsqFNrvAeRQBgQmf2AK+h7+XB2Uhtl4X55xaq4jyQ8UOTB9mTPSy7pRIeMgFicZUIc5S
# DATA BEgxO6ZEFXOHfZFFdKVWK71uDo2NW/KiJVdyHrsEQ6pJP+QTczvOTiJmalLLrcmFPOC9XirPM6iYlsDao4V49lOHaPbhxS4eTxlg
# DATA nxV80ZIXzo08ZVGL5nh6J3z9g21dYo7a6cZF6EBEUeDTGOWDUnSAbZLAbBfhikh18+08eiLNad9awWlk/XnFs1sZOmM+M9E/7qey
# DATA FcMElKYjJFeXIwRMJOBWbAPZWNoOyQjc56cNrZLMGoHnEMxO0d3+cDJ2cHTIA6lhjK8ohrIzbsPxe6SXcZ6SI+QMcZ1CfSkmxMrn
# DATA V7TNpimsnPwaVGquHTTXkZ3anJze+barL3LMOqaF6rXw3HIHHBh1Kmp1gxajYh1B6dcM+z5iGc6YKFeXaq0FPW/x8wuRFK06bkzb
# DATA PapUaRa3YKXyipJRlRQDN/eMsQb62uk9lNItKT2tpyENoR/y5YxuGf26z4VVMFMI4TKpIrGtedEZlISSfp/1dU0/1WWtdn6QUmsq
# DATA bYhKyRHp/Xo80xUKQDDw63FHPOT9tTXRatbG1t6bT1guvBa1lWPqFuGTC8VK006m5ns5WRv/YJj5cG5RETVjv4SKq4YvZWjbUphA
# DATA Ld6k08XyRTqgLCtz9kFl4f5zd2PmWjltzVwyTTzn0BnMbJqYfmyy2OWa40F1ch3Nr1i51Kb2QTL3mTWYxbBJ/qv81CATwN819ibr
# DATA o/xQWrRySbSIvrZa1hmT2OJyUKfOt+aik9Y5EeYUVwcrvGcekGYMy/6CXDopkXkYtac7UhNHCPpRGlZUrlVns+nPTFc5SNbFGLpu
# DATA vdfBcFeuRBSRKrcp/iyFFMDNrKepbyydnbEjmJwBsyQy85FOe9f0GlDPK4mTm88q5jwvB3qgWXn9QOylnD9U7kG2j3bw0tC/OWA6
# DATA HQdN+/Io2vRsXw7vS3XR0PvSXAyEzjhqX45TCTanx7SmwClYRNTCKzT2wm6GbhedbKDCkLO60f7AfhfZO9F9Zj+0EzZWImkSi/dL
# DATA uPCzN82f4S53q1hHcLxNDBvnXKEzqpmDX7n+YtyC8nGwoiOmJUdqujk/VJ2C9IQA5nG5MpK0cppBhAph6r15U/DZuAb03dQsTpyv
# DATA fKocPNvSEYO8i2W5g8ZiCe2K83A1ZcxxjK0Zy0Nf2mJikLgsYLnnZsaV6lzbn6uUn2hGDuhpHQ7MPs9+Y6IdyMX5jxQr+zG6ND+d
# DATA nkElSAeg79NZkn3aCDa0pDyLXbbxmyT2QTQduvoKCVeDMjaVDLcUlmICr1M8t9DvvmS/KscsHI2kO4S1QetZrTvUUqDWiCLB6QLh
# DATA szBHiiaJcIyDNKKBWUhVvVcAUy6JSjFhU5ilqSiAzGfGgUreZ+vQfdRKcVDZNAx6rsEKPitWfZC/1gVstl4iZmU7bngK0pRN7A3r
# DATA hj4Pl0y8XoqpllAgKbcWSJxWJbOlx4UFaLdFW6nVouG3WrhJWy2ZACfqk7357ByuIZwXoq4RGldjGpOuzvi/Pf8pHN5POXKqwDV0
# DATA ZhwRNQeUCXn7JrL/DFVigaUR9Nj2aT7OTtYfdselJWcQJZN/tpK8nZ3KX5hkQP7UmWoJ5+lvt+/cvklAbn7O2m8lG6TKpKRt3f5B
# DATA b9JROJqUiS1vJH3CbaHxJ6PshwxbxZGcFNQ96fUSbKD2DU9fLXn27ybe+/nPGfRJQHh02FnFxYH6GcfLW3SZI9DcdIXPf4Z4hRda
# DATA jb/6/9X/4HDt9/CqhdNTG55+I20g0srV1VX6F/7n/7t4dWVF/03Pl5YWl1b/Kln8S0zABIOyoPm/+l/zfy+//DKeHyCK7IShwsUp
# DATA PFtle2TddBeBaEdZL2vnCJ3HqARLteXaa8u1hYWdY4z7sAtSwt9kfAzXA0GUSlAhAUt3jzDJzXHWG1Ls4jFlBr+f4dvB5Oh4gQpp
# DATA eTrZubFZZWTuw6yNyHfEtSOugukjGhfw6THwktC7DKOR0N+gU4O+ZSOCbOjATbqPNyiiN/YH2onkwL4bCAb8YXYwYTQZRGNEFpSR
# DATA cRcQnX3WTRSQjXRn1niO4S6yO53+hQiNE9N58MP8P+D8v3r1ypJ//pcXV/7r/P8l/pdO8kz46vT6wgIchHycnCWbo25+0r7R65IW
# DATA h38l5xQER8e6lP7NkB7WD6hMWr4u3/7wwdguhlzIg2yfLXFl3cL2jTublG7vDqV2JXTwv89Ku5wqL6eT01A5JvwYgryBQKLAk0og
# DATA j8qwF8RRyfu8IfENxQWQw4dq9rCHh5M+wz2NskmOt2NpNHhQlsSAgtcKT5K//mv8pyZ5Ex18DbshipRKobRRd+JnIGDCBK2N6dM+
# DATA slIffJA4L16n1No3kVMvl4Pv8wOQBfIa0NUjBKyASnhO1ZMPPnBY8bm+uZwsqVFJUWEMczfascFZmZxOSU3IMp6W6Ouk+Xq0Kvpd
# DATA hpk+X1hoIyJLomccpMP7XRRBSry7KpTeSCUHVmuAyu2X6j/YXay+1q4e7p1dO6/qv1fPq6v6xwq8uPZae3/PeaL+Xlo+f6VeG2f5
# DATA uISt4PxjDiBr4jD3zuBQpSZ+iTXDmAwoxcL8WM3dt5OV5TJiUsPOwHUTwOCNPsnr6p7iCwa+68Ch6bYxT+F1hdAK+4b30vSdZJdX
# DATA PsgoTKGrZ8LTVmsPuzt44vIa4ije7Xd/NAFxL3mA92ADjjeN9zw5l8br9WQryyfQNqXeTNp0YVdJFFM4jhXlUoXN0R49Vbn/MJsJ
# DATA DmeA+Lej7P7gQO7Rw2TUPToe5zW9bLrDsM1e0udLPS2rFabJ96dSlFgJ0ZLk4LjdP8o615VRn7gBnUXMAeng+A4eKqet6sFyYu1N
# DATA M4OwoAVTSPj8OH1IixpWD3lv4ppVEnVqG+bQ4n9q/cGDEkaaLS0ml5KVq1fgv9eurtI9hx7RdDQayW6tVuMDJEGeztrsIAs16HWS
# DATA o1EbhsNiGUj+MPLhALPxYGZsRO6cANsE60BY9RrhswZriyyFqm3AKb3buHvaBxrok9DMnUVGHqxL+3R8qhLQd0fCBsUWVP09F/Gw
# DATA 5pFXomD2la6C9+4Zzvl5hVbiTGbPmrzzc2eZhVjDlVRDjrN0JksGd94Il61BhBdxsnoY6Lq2uWFpBbttWMx30Dp32BsMRkRAeSt0
# DATA 1iiBGKLOU9r2JVpM/SF0p4DCv5GcIUpqG20jDUwrkJ0nsKGgYNCS+jhs6LycnFcsN2gkQhU40+3e0QAO7PEJjOStbfQ/oj00hch+
# DATA ZzDaYLIUJbcIM93vkK7RprzBQ3WgDnrt7kl+3QbMh27xU8SdhlVgHxdThWnqTHcfj4MMYA8GAEfhAEELoar6pWQt6XQPDxmPm6w1
# DATA hLsMJOd92PGGrGL6sBzIGJ5FtYVryaV6cu5YSKVvsHX5L3LE4Lsc9wK+kCtA3hPdbNr3gHUD0vn6c95KVqPOeTH0f+rJsUm/ovxY
# DATA V8MejT4x9rw4jE9ZJ38LLmerHn1Hm9rOw5M4436n3codIPaxxuYByvHXmcDSAJFWAPLt0dF9zpjexHwTan54Xrh2BO+EcwNsyJm7
# DATA KSMzOWDOEk1FE0xYUmKe940aV/Uua0bfqDG7+0YtH/ZQrquliJmevPEGpqB7vZm8imc8tNx02sMxZh3H/VjSvDGhvbWHwzqp3HmI
# DATA eV0x1vJRdXiUlmvcm82jcuksaraAQfQZ7nKbNmZDzxNchLWbaztrb65tr7fubt2qgIT/sJEsV2bUs8MQ8u90e8AbN4D0tBYR+Lvb
# DATA 6WXeqxV+FdR3jlQpPzjOTto8cmi9VNStci3PEJt6sz1qw5ZigA36FpYWpjelyO4DpGluS0hBMSUd7HbgBiLAN9S0Lc+UZK3trapo
# DATA jAsj6HMgN8VBDRieLpKZ7t8zo4MsErIiTN4Se1xpeCDKJXk2jRDb82ScVrbvvrl9Y2tjc2fjzu3Wzp2312+37t7duOkWX9vcFMeW
# DATA SpCiY0p1W+t3octUqVGA1pCjKDHHBefIyy3Cunp+K8H01qc0peoA0jED6lrLeCqLQLiffY6PCNETfU40KspPLBwkMqh9QbnFDc5I
# DATA gJkS1xr/6tmvySYXRwv1Ea5qFHen5u5hd3yDPESSJbiWrJEKcqSMVQjxK+RwScepxNIOn3C82gecFO/MbIFKbDdUlJx8fn3hL6D/
# DATA aZnT/2dVBU/X/yxdubrq639Xll/9L/3PX0r/u0l8lFl75RVOeYlQzQrnliSKQH3iSFlZByQwSl4pViCklFdX1S9UBKm/B/kCZQ5A
# DATA 37ded1+ZjdCXRBUZZeovNP/pv3UCGfVknJ0MUb7jCicjuJL2OexV1YoOQXhZL+iqOYpFYD/YBZG8v8lDnzW4h5154GgV+qz5ffvN
# DATA W3duvF02+TgRdbbDyTg7iAUhSdg4I6dld2T8fsKoRfR+fu+l9rIwKrFQbbu1sb21/t2SjQDvQMKrvLeY0CmW4cgYE0vpxu13125t
# DATA 3JRbBXFTXEw0DxqZofBUQ8gWSwqGs0WaKrjAM3haKp9HMeoXX321PKtHpietd/C2enO9tbm18e7azrqTSIGuJplQk8Dqip/ASjuY
# DATA LjiBD7zy9F8nfxo9kS0SLewkJrJcBugtuSrQUvT0B+FCzFgElYGFt2stcKeVTqttzF5XDPmsZH/tHVPYXVNS9ZjDSiU7iIxA/cZB
# DATA LC+uXqPQ7Xv3KBmXXRaDaAejTumgjPqwFXwkP4FLX1p+laNH7a/K80wHR3cTN0WlxTPE9uuiAE/pCEoEFFceOkaoyWQsLx9QjCRK
# DATA Hw/Qzp0ks1k6u3RJnBOUwxVFAIX+VufByTXVyVy/QPKk+GwB5Vm7pebq9tq7axu31t50jrEKcOegabvV2/xmOxujAie327/tRcX7
# DATA tem0EkQebPhQ3RwOHZ8JiSilx4OcFPL7o26HoBzSPvralp2cEdQGK0T93sJTdtrGZCd4qjFtuz/Tqn+xnEvp7lr179rVv8ccCObP
# DATA Vq26B/QLNup5yoq9C026IA8UTL7ZnkmKDpuNOuUJ0IilGiJWtig5WakftiucngxZIOT3N+9skRs7g3Bo/3Xbs8hqX/+JOXeoH/Y5
# DATA 5gBpwguQPqpXVBfcp1CFulUNaVDHEN7USHKz1xsqI1gpgifQZAaL4lagOYBn+Fvp5tRvhSyrfv9oknEeLfxxOGofEfOhC8OVq1sl
# DATA RHVujV7i5Q+0YfFFSI47sJeaaiw6El9227S639rZ2dyWmrfW/7e7G1vrN1Pn1tE625HZ1hVVNVD6za07b64jGQM2i/UWKuE4CBNr
# DATA k/HxYCQyaSNJ3wSBGsgMQQn64t97a++ut9Y2N/imAfGCAgaipfRMCHztewhfq3cwK6akF7vp96ogvTxojzpZB/8iN68UzlNtEf7f
# DATA Uno9XnJzNABqvZfoWUVpydNa4lYnBg3b47G392lFSUJfw79vMNRdD9EGKjpPaM4aVISsYAGNvqvRf7HcNdSqgkSuVEOiWiPlep5p
# DATA /dphhoRjxhwJ3DiQTxkoJj8QR/2URF/YlKiLbvca3A3+wVo4MmyphmuD95U9SfYPx0i1D7ADrFdAtSsyec1FhKiZ9N/Pm7t7+ALJ
# DATA MHe7xMOht2SRUdXvDzqnMJn4+eUmvRZT1vXuYQmfvr56ifIh4X/KZ86kXY/0S1UMPTvnvtSGmMD2zQkqbGvIn5foOQjD53qayZ2s
# DATA SV5knCVdisPbA+CDuaJybTxgvRZxc8DMmeli384PPlCaWvr9UrOZDsiyTJY6LlTTS+qV1i+sz6JTbw1xQZ9Ztwp4ca4ySSRnBz04
# DATA g2rz0X7EsZ8vlGhzl8rN1/VmVsbuJi8bUfZ6e9itszG8ro3h5esw8JL0Xz1Vrps4AlFNlyMD0FhB11WzYgAPWy0ylVvfQvV5c200
# DATA ap/Wujn9K4gUefkNZViXf2vyL3wLnX/J/QjrKce6azcJn2G53cW9N1gjPneP6+llCtXN7m5t3FChKaoy0a4DwSmXylplBevi66ss
# DATA XRL7MFrwPhrb/hFCWWrtFJb6il0VOVnBZ/w0qpmiy6GSQBmCx8T8PJwVjHVhpgFC8bfxgin5mKf7ginz1VbNpetIZch/iUQGKLCf
# DATA lSQuxsgBIsDIpQN0hUPxK8rBSliiYgkqFDKkDVvCoEfTLsvNte+utzbewf+G/BSJ1kr0r+1kKNi3R6c3VaBRiUFmMFmxyqtJO4KG
# DATA XGUR/HDQAwLt5NdQIXz8qizQAEolhlGHpsPCmLEKlNIfpJH7oGmzT6wjjdy/VMpRo8ZY9pKshJOG7EUY9yA9DtnCIpUXyyIs/vtc
# DATA tvxpsf7/b3vv3tzWdeWJ9t/8FMdyPAegAPChhx04aIeiYJkdieSQVBw3iKBAAiQRgwCCA0piaE7FzvR0upJKarruH7emqrur7711
# DATA /1YcO3bs2PkK1DeavR77vc/BAUW70xkisQicx36uvfba6/Fb9CCXrTPJhlJvIXHpfLhNhFjr7mM6cYj4LHMaAnSjHjwpKspsQJFN
# DATA CTwJj8O/KCo5OEGepz1BmwwTVCFYPREHGjGx44LqiD6tFPM1nnMdlMsE41ouj8TpA486XYZ5NeEYqRXpMSlpY4DXxYQigcV6EHjJ
# DATA BcdC+pIrV3HTqdzI0bytvrrO42lLFqh+ZXW1vr3delusWBBvKUcontOJ7YCeUCMXYaaeNObDNQqWtUV7rXhf8ONuB3TsT+BEL8eE
# DATA tI9vRslRe0zeHxGlKxIc6NTIwQzcz3BUp4RtcIKY05law5BinAHRDqRiZ3ghfIcWf1w1ehYH1r14ADt8PiczD0FZulHAcjDrXFKQ
# DATA cXPUDBPLG9/lfhOMmcQ/CRY0nBxBcoaUcuz8a3yWL0X4kk7xZA5MBUqC3BjykP+KSuorx8oCZcFWMEAiQdicxThVYjDOzs/lDkId
# DATA qjpJdBtWOBocGM7m5yUrDoWxcd7UQCRbKZqfp+k7DxyWjaHT6IZmwQTZchajw5RouiToGPoufsOf81LkkU2JaUZvle65UVwzW833
# DATA W5TAcPoSFPul1EM8ghD3x+vbjzdBPaDOmr4mCLJ2mWBxCgixZKEgYiRdSNlT0rDw8lWTLPyAKkrNBVsDSc/UU9DqoKZQLn8ET9Yb
# DATA OOALW1oeaJCpZ1KbklGjvNmAMC9Zs96s6LrVgFdqDv/JOdyrG+tvP1xb3QkMszm6GMl2Jva2CSg6+oJWKGc7VV+V7xjj3p5M2sC9
# DATA AJbEpwzE3I9l8ks7W7YxDrIQHgK7Z/Km387zrEA1o2HgQFuAkvGgJ95NCo15XScMcrHorWbVBQwH46cthxGEPCL+0LRy7iHDL+Cd
# DATA kvQB5MjA6pzNvRRxUvo0pkyDt4i5gHSqaK+q7N29zZYDfK8RU6QDJNZzLAqUTYK8D1Fpxi8QT2imyIrUJqizJF/Atd30iuP8vd+a
# DATA /z9HfV55GFC2/Xd5+fbrtx377/Lta///b83+u3062Bdn7wEYCyE4hTxtbM/j4bh32MPUym0zxxG54OlEDChfocCHmaWeTQzrLl/h
# DATA HLnSGHuwP5j05Q+A1RRvyJ8qGvhKbchw4L+MtfgH9fdAQenHvs+tbG+vPVh/VF/fwcgHFEQgUdE4/nHhrSq5ezSi3UnzZvEt73W8
# DATA MV+rzH8nBj5WeQQWvf1+O0mi+7gcaavRu45KUSHGhRjiYDg+Bmck5liptj7efM1jOLFGtvLR29HfRneWlsmvkp2yIGH0brK7+9pb
# DATA r+4+W1ws7z5bOth99vpBM2YW5lnxzKbH1NEWq9Z5e3TMCMyjDXsEXfGNEUZcdKpSPqctgcFzyFyAEC/R7du3guaJ2TsIb1IPVSEV
# DATA 0kMV4l5n0I7VflKs9CFxMJumrdO5FRDPXwtQnBUVrInDwCMC+vC37bytB5UA0ATWBVbfO2jNjSuxHDDsn7gEf0XHOpTXDlwiIUcl
# DATA 5ubW39Dg5+SlAxV1v19wMpOLFbP4THrD3vwAvol1EwP013hS5KPEWLXAcMT0Skf0Fr+GBtv9RE38Fa1+d5fO5Z3iW7nquwTVc3ZZ
# DATA aatqVMtLTUnGlGpQDiRarpD65T05L33pqgLTcnuRpqUSy8MV/KYjoM5aZ/V/gTu+Uv570dlK67+VmzfFpQX3WnGehh0SCs7eUxbg
# DATA kErIKGI43EiXmhEFjVhym5mAFys3uVkgwS6fLTXuDDACuJKnzeJ0tPI2HNl33okDy+8q3IB4jQL8zvpw8jbg/zhLFbxreCSqIQdW
# DATA C7wG+/KN+hcVZncwWly+Hc3TH+PuACDHYDaW/JTa+qnZfYeWl4MHs3zzi7k/25O26zNkdOFmtFQ0Fxs8XrS7eTna4vmE8sRi+L4j
# DATA EcHi6IP+kDxT7OUgfVUqKuAZGOv78RRvtXe3JFGubtVXdqZRbEmeOdLoq30zhb4CbmmpxKZI6eVm0VNjoywJMTT773OdJb4GfWvV
# DATA fyS6a/xev+epRO/Bu73B4dqGs0RT2vd48/7KTr117/H2e5amU75y2uv2O8z3eLbNuZVeSQjVAS5JSQGJMdMxSZEmYbnoFHyYkYkA
# DATA 9UlXgqkG9EMp2QnTh319Y6f1aGV95YFSHSl9YUb6eZNdq+s+z9a3LMata7CeCUMYzkIxIH9h9voQ/CnNBiJKGc/YwGlzJns0FUxQ
# DATA MGMESaljKfpeDVkH3izCr6W7aeKJUxYL6LB5BwQX2qDRUWmptLT8hnJUsj2vsNpQhUZl3N+0pvNtbPwbl6QX0sHXojM9rTLzZJUE
# DATA Af+GIRYg/OP5nIYbxLLOlXqHmkg5QrGxpviLbNMsnp5xNwEljmQwFgUwaSxU3BQ8k4ppSXk86IWAd7LHcHXj0ebGtqO2DXAW/3TH
# DATA elyKnJHq+WJQ3Tdj9VocgulswGCBvg63MXuI9E36PeeaEhRxBjOWBC0v2CMkcddmiTsOPRcyKDoJV9nG25I0aWUvkTfIVtpohqqy
# DATA vGa5nCA2mFtTQ/2wy4VBIRQQdL/jZ8JlBei5gO82CIC+6ah78Z5Ud+MxAq/4Vh6aU1lFU64IecEShPBZkIRuLV+OH0gBSAOCMvfk
# DATA wWQqkpZC0QY87dNiU2oNXLm9xAEcc4Vl5Jo4/qib1koaDIxE4y56zjhK3aK1gXEh6bVIaDl+sCHOc+BVwqfEmuBmS8XGUtNyPpfY
# DATA cY0qHP7AU/GGeO5GfMOgo5+eDFE0oAcXzYxFHXkZO1LAJ0tSZCXteq+vXoXnhUBbVU1gV2mIVlxk9UpsshW4970Ij5UFLEkeI+GH
# DATA mcI+fjUu5mYs9uHQHDlq5lJV1NsMKCzkY6CMwkEV+yDq0l6VyieMaMR7taUiDr4x1qaTFpOVTEJTmEaG2tMFW6DJkdaMv3U17fn1
# DATA aVQaQktMw6kmCZVaWvuzSo8qbwX77aMDi8zWbNXOW5kur0L2SA8ZOpth05lSyGOmU33IAJvBzw2/Ets0G8IoBe0rKqChzjDGqBwH
# DATA eqYh3mhqTyUzOZS1v8u3XCXq3IzbOpOirIy0iajXYMn5sIv6QNZxVzgrSHEuTBec9NwiD6M2Kk6CI6jcI1LBCIgTezHoajHvnFMn
# DATA kkeFiiB+IDmqhHEkvrAXH/eSBP19rMV0FmNnhQjHnRYHFQpdFJe4ZUfdZ7ICmT6Xnu91zuU61HYHDlshTI8ahgAwkhachPisgQcn
# DATA fVrQZ1T/0GydVVJWN4cVqCOZzr9DyGa1GRiFyT+pE/7aNwaQavB0LqYwh4UY5uqkO+GLeEySU4BOUoRUuyXn4DykbaF3G/7TTSiO
# DATA GtTQ89jMLzG+s7L+oB5i7HpFycqpzZQdzrnmU58l7h4PO4Ar19Hy/6XZaRYrdVJasjg7l+YYk8EcLynVmojQ/HaQkKZKujMxaVcU
# DATA zuLFIX4sz44pInV609N3yvS+VEbDUUFU74YKeVJz0NvPLw83CimHpD6vMiK6DkhUiPce+xTggbFzcjxKlMtbd5CAM1E72e/1SPEN
# DATA UXoAUlJbljnpc7gtcgXIzGH89+LYc1AIbaS4Bl6xTxIkvShBzxCV2f4HlaVMYyr1cQPNwk72MCgHS/Pmnla98ziQmRiSmjL88dtz
# DATA WZSk+MilOsTthj8qDAdccnlqxB+vUaFZAzcuKELtyK/QidmvVPI2dXa23nNP/PLpPBuLyiQnFYp0IVlg/aA4Q4ZSy5ShY2AmR+f4
# DATA 24Ui7OZWQ6gcW3NH115OpcvlUhYQUBHXFoevA+wIZT5JSCOU4lij87kdtwe9A5BCONOb9jBsWM0LJm+TibnwIizMZzj1nBoOU4ma
# DATA epDgvuX48eqEcI4kZhRUNEWmXJWcewI7traktrnu4OQYwU4Lkmj00DWdTHQTdIE2FB++dl1XUNCbbjFcUUBkNcgnZALEmQU6Mvod
# DATA XqCzyCJGpSnjmVJHmLIKYZpgQG8u3dMozGWXrgdz+ps8VTL7oK23lEaMdtKt41eIA/TmUFLHGNzQEyE3c5mzThWhMhmcq5omKzgj
# DATA n73Roy33ZECq/rnZN/bQ2OaeHG1cNZiqOgbMW+eFvw4kcMv/77h3yPh+V+oCmO3/d2vp1ut3XPyXpeU71/5/38bn1VcWTpLxwl5v
# DATA sABBE6PTydFwcAuixDZGk7JgE5zTGEJH2wMNl+nhklrQkYDF6XgFsjtde3yI/nZzyitwdEreeKDJgJUrPfHkbwrk/RmcBl/aDdCD
# DATA j4FMBRJJBrz8pvsFml6Ec5dO4BaEoul0aUjFjqZj/InT9dt7gu35SAirDICsVWkP8Ukr5su02lJBympcoYAleSqU6Vkq4JUtJrIl
# DATA XiWgBQlYBndzF2O8qs/CU16VoRL6Vc+WbOqgOb7f6GINgv4tMJKj9hjxSJYVHgleMSFJxAXYE3XaPnmklV22T7jp9gCF3mBmvrGS
# DATA 3nB3XNvudDwKrruYXrk0OOWcZDqRktWJ4TTYblGyh17ZhNkAJH7RYEoTNl3PGBVp99k3lGk1Q63GTaqp1HDc2Rr/LYVi7pRxvsbq
# DATA OAymeixWZg1WoXmCKUqcHBlO0+73hJiU6IXmBp0lHFGJgZeXBkuhyyqWVoZTvNRyllpYTCyEumrpP0pJhmS0gz7rzBdkbxgxhDov
# DATA jZ0QC+U8cX99G0BWjEd8PJwsLJbS9J69w06xnH1TQ8nOwB/oraY6/UvVMiXyI6d1yynaOtVchQtyKujJmQN6cv7tgp7kcCSkawXd
# DATA 9JLtrMxEVdKu0mASvH37ltPhmva7xqF6Y7GYbj1RmYpSuAXNH2VJnAwpU3cB/zVIChRmT8QIAKO2V2uJw7izcXNKwftYC7Wcwx1q
# DATA NiHZSyQU8IlEqVinDJpIsVRr4xBHXNSiM6s+0TiMTqN1zcFuMsyWgw9EjW9vbazvtOrr93UyPjTjPsF2iteK526LBlyl1yZlIwOR
# DATA rmVECaL94fJscM4JOky6PN6X4KiANi8kMwzKL1jtpGpeje4jy5CYaAn7frX3x8MkiTBDgQr2ViFskyECnu+jbyVm/uTCfgIw/HBL
# DATA vsKxtoRBIK5TEMxeFwRf8uXsED56+3ivd3gyPEk4LpejaBP2ZIa3pIbSHAwIkMcb+Lxxrcb0SAHv4cMxQ/IXjFj8glHOzHOW9sH2
# DATA ITU1yInB3Vg5zlhuqmQz0Y0KzFvIyqICj/WCl7SsRjdjYR2EUQls12vVC+ahbk+Y+4RjQj31t15lYroU8pWqBFgXgGY9ScfuCrJu
# DATA tTCtPrJnqYRTTzxOmRisskY2acL7b0EaAMvvXqyWk/5EKwGTLgErimZqI7VGryMzGtdiJtADXNAcgs0aZhi0pM7vI5i2Kmr4dIAG
# DATA PyyyMuaHquRSs9ikPI9H++NKb7jQH07Aj3pBhwt7cDCWk4sxCETKUNeUmR13hQDS43OU3agFalR5SXn+VO2+oCZNva5EBL+RVsiz
# DATA f/t8OvVB4fn3T3Qb0z9cPbOe4ql0P+keg4Na6AzrRJAXPPABiUcgz43qggqcp0ByqMM3Dss7MJFQAw8vELDrZgiq004HN0VnlQHx
# DATA S7UqlGZ5PLA3Bj2F0cy1vuA/nTZWXJU9ymh+UXmBE1QIBBsLsRvyXKI0UjNwN8RPd02KS4XGvPFSkwxhNYod32+PIItYa3gyGZ3I
# DATA ixPCnaotvbGomCb3k7oFilA9QEZqUY7xJ/HXOlNA1YatDWhY5mCK4hGeIhkjE76eoPzLQCjJZEg/EQ5FgqEgxMs52F0YOsXwNqXE
# DATA M+j7ha2m7IwY72QA8XTbCQH3F+yERzHkdzvZP4qMEwMkhHzx84uPAScpuvj6xUcvPsQskpB08uMXv4CckNHFxzKjZOxAzYML/fsD
# DATA wSqig34be8wITh9iJl+WOvhlCf2EwEyfYLV/uPgc4JuoFicRpV8XZAoB95shwJ4MepCxWFRowENFF5+J9/+M6S3/CUDM/TJW2wOG
# DATA GAUQIynjcEM77e4xmsdivoBwVib+1KehMplHtNnVyVD14PtfYOrjn2PizY8A7UqMTDjfp7gRGOiiM7OKGtEuC8RIGQqJ/smQQRQg
# DATA yJJuqeNwbyCJSF4CQmM4LhN8Sw7A52lN/U1kks7F89jNESoPFH6W2cJBfPG/KAO0GI5PLp7L2gpnasmdF5lcPkOEL2jYLzFT9HMA
# DATA xi9Rqz6Jzrzle16Fi9D/80pkpqFmQHtB1b8SBcLLgAwGCU9ffGQ74+rFJZiF5lLoJAIMp0AYPahiMV2zvFgQH1LGcdYKBYWAodfX
# DATA 4GF5+rn2YP/IPjHyaMPsFmB4n2PWWMis/fvp6GgphG6p0Bquv8zIapKMe7a5I+nBMGgNx8IOICk2zVFQj0odmgxthBuFomWq89Rr
# DATA dvf/byvt7R8VB3qpgWDqUJBWpUh2h9GsaN2XWYUT1Hs6u6LDSoxCNNGQAl3rYcV2B1m6cTgQ6EkOB0FcjtGVtRGXD/hNuFdsNiVW
# DATA CFsvKE6pRdZAhsZCZSFfIgNvi7wQVRZsznUa2p9FZf1ud1QjZG74qlGszEWiDQ+hLAsQSad/zaUCVevW80IiWYvDlMzCH0kLno5X
# DATA 8kO0YIV5ixWlJ35WzZh+Ul2qWhKfS+OZwVOYOqXmM5fiXFqQjS0tEcEwBFo8TyQphY9yeTAso2pghOkK1DWACEM+hPlc6fIBuCbi
# DATA nsUeIjDDIHa5xgpHjJtzfPMs12wn9AbPOqlr9p/FSv0dL07aJO3VGkhokkdgmTMx8ZGLajIvVijXAeymNhr+NIh5yysWLHaVjqB4
# DATA +MJebUVXZR4AUOOvTevRBmeab8ojlXUXXf3ivZNeH4Qf7e6n354RDszW4LmAYNMh2nTFpKWWdToF9y2lPZTcG1bUsU6qsMuQbUyU
# DATA HzgFns9Z7ls4kQaPKvqeWwhvCbppaTbFzIPSclo5mezjlB/AlUL82nuvHb/W2Xntndcevbb99+TbFvT6alTfYEXTDK5ZiPgQSY8w
# DATA cMiiKFRcazSO7FJBo0cChhHEGhyTUmRB61flIoSoZDOYsxopUjuf8z1CsHEl1YLiXJYjGbWbSF86k+V7U5or7HfpF/M7qbWxRkpd
# DATA NUbLrsNInmcuvqftpDUmeE5RoFaBSVxPI1eCOpi3MFTBYbJ0iiuX23RAK5d/etLD9LlqvCWzdIOazHI149MNCDB2CzFTnxzNkgzm
# DATA bGpU7P5aCKOpsKUckMHWicETAhHTPuVGEgndfuXG3ikZKQ8MXFgp5HqrlM39Jr4law1aVcd52WyMCTnrY2WazXHQMlP8IlMIxnaj
# DATA 0sWmWU8C+LAhE4jjsCpLdRUxQQbeCJbYNGMJOmK4R/32vmBiAJgUf+c7jrdfrr6nNM3Mf2WCIwfGnHSpChuZ59VQ0FTTVT1a0CA7
# DATA Dc18dapbqzFWDl9RhQQwTLylNkWS91RZKXJ6QImnxXCdJLQ5VW6T/EUOjTcO0IPepMWNlhzcmFoaIl9yL4Zm1oQPdMYNDRviqSdB
# DATA MbVkC+XYjKJ3yFMFvRptT4ajEaKkHUok2oQuVaKVSDIvTKTVS0SbObssWpbEWTxC0FrpTiVG8BmagO/fq3hzS41WGjeUeztdycnF
# DATA DylDBWCI5wVllDsUQGwyVdSzNuh19LiBA5y/CZjL3Xjd9zttoa4Ggn4KdxeL4YDtwK6kunbJfcmq4kq3InfLoxE788OvjrrtPkZv
# DATA Z+9S7+Bj5hV45CQJuzPn2/HIkMgNAHUt8a2Yrpy69oS08tPMN+iwTSYfwItL3za8DUML2FgGctXpTr18ePoXpVmFYxDrVhFcH5Qc
# DATA X4Fyj7RfX/MZ6zNU7eXKJzlFZRKHbZV7Yum+H5omOfc1sTYHctQxIC9z/uTMk4q9I85tpCwXfKiTNmnOIP371OOkzk3w4pega4xM
# DATA zejFFy9+EV38Hs6ceIlzEQRHABUgheU8aOsB1dVHqDX+8uJr0FaC4vhPoDL+GtXln3AHfjvTzKRoJnKw7/Ae3Oq3TyGDBylnrl6n
# DATA wpxjfl6eLfQW/TYHroS6dG4LNb7oYGq98Lvll5MSJyCLYChate3SJpt/S9WovHbQjnPc+A/cscjbnxSFcLQsKMitcYKZg6SzcmVl
# DATA fHgC7GwT7xSkkVP0vdZqiW2j1Soab4KJsdXmVwqx0vITzD+oQ2pAJsn+kBMBJEJckRYz1FdKOYK0nt1+h7ScFLZF4hObZeEXWf3I
# DATA xsaaL8K6QXOctLMji41VgFMZjijwU+aEQcszik1on8MELCfjvqnxC3avjIoDbGXGIJTLGDYD0X+no25NJQxDg2JNvoN/4K1Enyrh
# DATA V8UwTgpOqsYuTWamd3BYSqZ7hMUB8CFy+hK7uSPd4U3D+m37TSBFy2NUuI08p4YcTlPv8iF8labLkqXwOo6ZCpBkY8Ei+N8at7+H
# DATA rrlcvOs94m2croGONsqv0EAl2P5MfDaorKYOaW6jHkzVVINkRK1v6G41s6aWky+aPM3abaTa33yYiqYDHX7nkxx+twwAeEWdJfCX
# DATA MgUoJb+mnpZYJWDeF5PWQrtHq4UU0GoBU2m14oDrKbGbVC9JlZnjB93T6Xk5wIzQddBfx+BmFF/8G27ln9LundMgZFkhwa78ZhQw
# DATA mbLKuUSGUc5RhGm1YUf/+sVvoRIojAyqsMn/EUqH+iuRoMTn3BpIjIRVf4zvfoiWPJThhEyAIl0pEq99SImWQFf+j0bOcGzZ50C7
# DATA aMvCOgGBFk6bNQjPIKcBgxRPKSVSYemvI4DrKuO/8KB65fDv2fFfS4t3lu64+b+Xl5dfv47/+o+N/9rSMO+YqKM7JgQO0u578V/J
# DATA m2JzEsxyrzeBVFzSyYGlvSRfDJiPGi+zJ7bYPyGMFH/5iDDMvvgXHx82kxkZ2xiO69RY/Fq3pRK7lQznPVNqKlle8Cwv9wCwojc5
# DATA JQNu1YJ8tmPcC/HuYlz5yRAc6CF6Gg4y70ufdvJoN9WKseFQJO2uxaJGNrLi5BvV5dtNhSu9PxwDgqqGAcIgdO3RSmndDDgEha/q
# DATA WZuSWIqf9FImAKmZEYZxDbbqD9a2d7bei218JxPZico97A/3CvG8xHa1PJOlR0ig4lkqNzwGLEHNDh6X9UGySdTqBCY4T9rcB1D/
# DATA 6sbWfT8hM5SUCUWr5sx3xCR3+cDUGdC4c6ofcEm70kgne3U9MKBBUdaICPExd02a2SRlmKxoOuiu19NgRnFyBX7aftItB+2hBNcB
# DATA DwLQPi+xYAMfC/YEeYKaaOeG5d8eEF4XHGXO8/RRC+wv1dHsowDnhhj0fooQUgbWK1IwBAJAYYakj4+aeYtswiU7hYViSa+EYSxN
# DATA mt7Z2AD4yveQqLdttygqQ8bt8nHUxiDDLbTdKaOPuXaxHh5E5ENKev9jtA0w95ZhKOLA133W3pcUK5PWERt2AMGzFoIi+pbjXIbs
# DATA yLwe4m0cZnhu1J2+SmywUOPpAHXo6qdCWKc1xzpMSd7ASntYS0bx1oryqjVdCkrGgouL5x7/wpeD0RmG0r/XSQzrhWVUSLFgyPiH
# DATA oh2gMBCUnFDqjbsynDmQx75dPoCg4bOl5dLd2+dx2DERSsrLwlc31ndW1tbrW4DZWV/f2bA3EkXIsxhR5qEB5MIvhof0dPqAL8Zj
# DATA +JSw3fQELKRwPAwG7Q0XMh8M6cdVrMiUKmYJKTn3o2JR3kBmZXEtI94ixcqhd8cZgmUCYTHgpU8DaqhQZByBQahaH2VMRa4YnyA8
# DATA kFFkBXLbCWLw45IaqrimGcPpGA4CChGpBynmAHo2x51b5O9H5FqmAsbjEJpcsI/sxJji8TwXgrNBDxP2AoA/LOYn50FgQb1oAyr/
# DATA sOXHTJnixCYHcKz9HCrZaDycGk9sNioLTbCXEo20QQaHeayHu5oSrRh0sqaRSumHl0o01YDpbW0K0gHz7ACQSZLV9VTxGmVcB7jM
# DATA qXuYVGQu1HhgKoF9CELMy8KSd3tSKGZhJeZNmVII5UwxY01pZMj3Hi57zy8tLi4Wi9nwidkDtPGu2ELCuZJD3r85chMXc4K8E7Nr
# DATA 2HJg03I15DBdIRCgQ9i5K2VQEXNTkyXnUs+GZJi5uYf1ByurJFtSmvPtb3j/y7sFSgwFtndgoC6KqRaQAnclJbuczuyaY7fyR0IC
# DATA BJ+MRnhYntKItJbSUkhtoQ1YO7Wls4abFhUWxWHXUNa0xl0h9sFZQbpGVKU7onSayPbAK/rSvcYLUP5hUyAK0gP/Hd8xZePFaC8w
# DATA J+OemVWXdu0w4BAyMtXliHBWCqyWacwjzGgpUXB4s4aXMcMwDE+dtLRoORB4XFSmnIK0BtPRQU4qVbEd6lT0E+UEHlBbWh5VlLtd
# DATA vewB5Rs+nFzmYHLVhxI3FP5A++tYwryxUMhnzfTpWesYGFZpwE+BIRJF5cAYsMlZ/3rFaUUYnkfLAr6DzrTmqTVANfc6Jh6XvlvM
# DATA F6ke5PH5fM8uEZFuclBHMYmbhb0+U2R8GGNnUeZpyrQTh3famOGkkf+UYfl5N/x8NDOePvyTB4yp8dPhZ5RXgE4TYcDtyxwlDO9w
# DATA pWUcF6YeLpxzZ46jxUseKy51pMh7nMh5lLi6Y0Tm4eAKzhizny9S/P40eczlPInkP4UEUEJMJAl95MD8F65uWjtyiZuClaYJ7uD7
# DATA 1u0kq0ocQ1XmFLny/GohLEpqeGWTNaoFyWddVyRTsbZ+SC0Jrrr5prSmNVO55D4HZ4TlE+kPhflHs8QLpKZHaw+2VnbWNtZb2xuP
# DATA t1brsRVoK72TOPxoRBA3mqmLudXP0yV3vkxuP4I0GwQLZRktcXeDwrUenZ+0zYJ80aP0V2o5uHbKAOByUunfHq1tP1rZWX3HtyCC
# DATA bp3rF3wZiZs2GOlyRbNDiLD5Z9+9UDKmHuqoeZAsUIM8J6KrHVtfZN2oA21p04yFdeRndKOXzNToKYLQMkpBOEt5hFY61d636WnK
# DATA rJPyMtE5DNy+VD0Zx7FAZZc5dTVA4jYyIte36vfjdNzSPIcmFwknz6ht17d+uKZW4asoUCSR2P/R7FUmZChp+aLdPIE4ODEE0d54
# DATA +DRB5fXoZJJU5jzJphGIXJoPLZyml04ypGGdnpn6EiZ8VyBI2aukFkZckDnzGKC5JWRyIAJaEj7SahqIh3HQ1D3JiWyrM+41eD1h
# DATA S1mwkr8JssVcAJwrYM6XVNJwRYxBrjk5Y13XegDNox9Nc3vgtmJa5yyKXHl0b+3B443H2zQlOytbD+o78Ww5Ao2+60SBizIQ3uNd
# DATA Tq4tFByoiBhD9KqBED3lCaCtSHwJz37nykfmBARhIQpwfYOT4z2lzkCLNfKRiIHRGIMNan9TwYpIRPBRdww4CgliCiHiGC5KjGID
# DATA jZEyW4PHEWbbViI5toDrzq2V+E+ijLAsgVehjTCWlWdXNCpjJp8rIAxGyARlqwhZVQJqT/ZHxlMwa3uQL3NwqGF7N8X0ifM3ri2Y
# DATA XGgRPwSN4q8JQwdbhjlRWUk/AN5futEZ4JRQowkBytlFmhLws3dw0EX1zNqmLv0YAi4BrDNqYzsr0TruEEKcAzpuDwx3RcgR2gW4
# DATA wiCTcGRIZ31r7Yu3vKei4hkaiPQKpqkPpEBqnS6Yi/Ae6Qgdxk308KypJ33RQT9mttB4NZWHcQFnyueRdQLK4dFZfLpUL9QJk975
# DATA gWdpx/ypgFRKBzBd63F+NQL0q9GO4JNqQmCBkZOP5Kty+mC/etJF1jtOjnojQKwdENyRPGh1GH/SsyyFdgtzVIN7hn4gtHPkxPry
# DATA jQeBDO8QR9GGeN7WZIjUYpBCTjOBXhSXQBqdS8HxVLYfNvZUXOuPSv4eTkmfltC+Rn5axpXh2LFVqra8MqN9yS3KkbM1Ing6yGiK
# DATA Z2GxmMXrgoIoM0xJ3UXILnwJ7zqivADk/jRgfL5ow+z4mc3MrBJEwXTZjA6lSwX6Q9lRqVVmrmQ7JimPPzFA9iCfhrxR5O1r+ia+
# DATA hLineyHFPOkIZ7jumnuUlET8ucwKs3fPcS76CwNNUi0ZyzanFeSlTG1c6SWi/Alkhi3gdJQynTpdy5D0MPc3V//Q4x3SvTSlUpqF
# DATA 694S8sPMya/WcH01Dl0pbaBXQhVrMUw6R5TQJBvw5Z225UsvUcPZzDNuaCgGi1htlBguJ4g9Y0i43kuoWjOcPNORFTC1rn6QL4OH
# DATA iMx8bPee95xgi6bvPFP9SXJ5kehellSD4pNB+0m712/vEchKnKaPvpLjZLqamtqFyROpgTEHZ4tLe8Nh3/RPV0eSjPIoerlK/WxU
# DATA xQGv6fivY6m6mfpWVrHa/yeV7M8DIKnqFN3unDIkjAJZXpaYJgDWwDl3cYs4Hgp+Nxz09jErNz9PkF1HAGjpPfQ9VUQIRCu8XGZe
# DATA Krafv306dDz7t7po4NX3/QVT1NLGWD8NhGQjV3jvZ6xMKM1BKwlC46d0ySrHb4e97jOaYSN3ZLFjjQUqoTAy1asr999TPkK8q1oK
# DATA bBVOrnXWOsJcC3eIc2DCa3eNS5Kb9YfiOJ1fX72xWSdriK22zqdn12gPVotla1NaRAHLWZIJoD7YwokjkTTtCjEIn+qTyBBYKRYg
# DATA NnsUb5YWFxXixP6wPxwHijXtxAbJZbVVtYLBKhS6RaCNcsKkzqfoi1r+aL5S4xk3BS3JlSRVqaALc5c2VH0TcWIhTR9o8OTsKnBT
# DATA NNpOIBQF0BV7E/EcqwMBigpMiN0RaHwwc6lU9k2TD/5iMWBt6FeNYRpCdTWNKoEjl3x4qp2FzRygLdheW38g4VtRc6/0fSYpsrpr
# DATA A+MYwXLVaffBSMTiJ5gGEVES54nDWpJKJLW6k6P2xNArwNRziRgzClRAKolDUIWhnmHydFiWBKEzOkpbS1smw0GSqDCuZadzilDN
# DATA qboCOCutysdIVBGtahHEWQ1AMMW9WMqrNANWlyiUTR3K7eBCQwSg7aarMtwnyM/PPMs212i7yqB7k2xlIJzQuqdVAbRsHLHJPFKL
# DATA 9UQLreYeQsXRMDrbHdBqxuy8PCbeebJ6a3FpcXdwbmYdPx6KQyklV6LONrhbTWrKE0H+x9bY4YIExT0nKDJ9ZUuYrY9deakAQG7h
# DATA HRF0rHFqAiJ+nkFo8A0CBeQBs0tFcudyF7qT/QV8bkETCKnogByoi0UzRYyiGv0dXFeoW/YUavhjDCYWvKsm0wBD5XJeNLtVJcop
# DATA vxIi05TAK10K5/yARr4BO0Zbp5STjEHWR37LRGZdKCFpUbrz86KTJYvftA4zmBupfSy9oUzGFcjencLB3lnZbt2vb9bX79fXdyQ/
# DATA k9qcHJDRaRnqKTe9ETVYDqMdh7PUz4BVrM6qM8AQu3DDTR2litOlp6pqaH/rvI1CjrCTdp/RsWg7B2xIwb2H4swpDnBvsseS3CUj
# DATA MUKmv/qrdgaPiCWI6BgylZFyJYFjgGDk7UFkDCLuw1pprPgEtLqJJ8AD5TTVMPIQmfMAow7FNFOLkQINlBIPhvHsCMsa1if7tfzP
# DATA T4djTn3TBmS2Iddo300Nyc2nBrxEbC85/Lf7LWqAG5FrNKtIFhz1W3koOnmUVIkq0D4lxFeH92YVp8+rZ0AVVTM2l9eZDsqFJ86L
# DATA ofVzzv5ggBrasWCt/+MhblNJJDfkrWbHmEvQgTopGOhFYVAvBxc3ZXVkkLLEzcWkobHK4N1tsaOWi9yn5kHFapDnV6c96XpEGGxO
# DATA yJ/M5Lsa8JBL9Yxx3qQHtdj+8PP5eN7bCmcsh9JX4fEBQ8b9AnnnzkHxZrq1APUXcxket+qPNsTZHbUKqxvrb69tPao74Bv24q46
# DATA ruO03u092n7DUYIehOWgkHc4Zqv0kDKa1lJW8qu0bXKay0wICrdF6mUUv6UhXF7l3JmH3ZQ2knE9Z1VG4zRrKKYDgBrPS5ZTzEys
# DATA 4gyf58+csjSCsbIqa6wltABopHOeioVcPG6rC8XUuFouMUBKftshey3IEkjYJoUbt8Eg5Au5zeCog94ji5j9jVxvVex1moaVauyR
# DATA JYMrmcAVBJaiEDRRyy33AakvZvV+AFcVgnaIgYa5+TS81eBaNlnILEMxZX278sUMtVjj6JTjAgSniCaBKoynTgZ00PZiN+gwY6MX
# DATA cCCRZ/AKRlJl9pJ7yvkm0Org2KjTfa7CkRhTFVuzQ+NmhmSYsLnZkLkwki5MrhlKoKleWURAl9jJ6XQqt36DU1a9tF+KMVbl2zY0
# DATA UhoYh5aIc0rjtteUK5crEn1JBDDT598X1Yt2PaxoMvHkpde7LMaIAwgh7CjIK+sZU2mh5XXTNZSyRZlRx2lzWWJOrRXKm+0kYcdR
# DATA SRAMFogHnn3xG0Za/EZ9DuIJ7kvjQCKmQWfTVurkDP9kL6bW88jJ5ZdRnHViXddsmW2Lba5WcEe+VSHjvyPTlVk0G6K/YzcUhBzH
# DATA Bk80nVhbDN+xxgGuUUQYxF8lvZ91o7+N7t65c+vuLN7o9fUfGrKQdkoFT44eKKL7hXH840AYeK1ghAaUmzd3K9m/i9+hjCZZ+jqI
# DATA Jak88hCTlMNmzXLYNKfJcdC0Ny/KmEZ0LfOBrT7e3mltP763vbq1tokhQlv1x9t17huoQ6howTh2B8qi93LhMGT3dEJgzHh2jkuy
# DATA ZHb78aKWiuUlP73zf1ozTQ7VIk1jOBdd0K6SZWNniAkNpGkeYDIH2lqdaKkwTPRuwHhRxnDRgUSH2rG3r+vzR8GvLxdFne+UmRIg
# DATA lzI2PiIHN6YhG9JscAOaDgSlvRKsMKicSBpTeiLOyOv1VV7I//Xx2pZ7Wk5rg+d8AFPTyQPWYev7Z85aSK8FcxZmCnxa8ps/E0et
# DATA qmozHrwCibTsE2MKekgwh8v5eUZOtdRJhWTOORaO5zwmB0sIHN3xpMW8tsWMNfEjk4ldlF4i2aBrzUkfeM884DKbc/9lf0toMAE1
# DATA jVw8ykPAdSaT4/GYBuKHVBoSfQAb3k9aHXiPF8v9jXfXxcK/X2/de7ix+oP6fTFaYqcDYR1LBf95MB3jjzmXzkO5PfX9tOyeKRTj
# DATA 04VOqyc3d/e9wKOZKfxoG9QP80ZQTM8QN5MnIEpj5mqmASqW3K6oZhop5niDvUzOwLTSQ5kj6WTLnUL7ab5EU3nseX9BNrzs1Z1j
# DATA EX8TVq3LW6lmtodlWbW+oayEr8JeTBlPk66YRfGlf/omHvqMcCIZDZN0IT6b7g77fagvIoeCytx/eptPyKJ1dbbEq7cOXtI6eTW2
# DATA RGv7v3Lbl7/1zs8XzmLXFCaRsqftTsgyfaFGH7nAOWOaRS1/tsrL294uYVfItJR943m8gk6R0xJPmk6Rs9mvZreLvYy5JrfRws+q
# DATA l6F+90MqfAOCZS+z72UZ4LhwZVjDcvK/nmYsnGnAU0yMBpz8SxjPLmdGkpkCuRYn43Jm3r2rsA9dNifftW0pw7b0bScsTGV0Zr5C
# DATA oquTsa1hdAR9HfuXguJJT6Xi93D4hfQOcbWUBbe6oo4/NNzOQ7YD/0SCYBBKR0ousTVyShk+O63FEtgkno5ckhOuhHEpQpgUc1d1
# DATA Zsw19BwSaRkybBiZHFHHwIjtcai0B/tHw/F0J877a1v1VUCwQB+S+qPNnfd0HGVPwgPMYMuwrDJKqpOQEkZnhMiPAHFFA5QV63mJ
# DATA NqOtBJx2VYyMIh3lg5svFGZr40dGoUSSRni7jFUOBw7bbalpr3bZU7e8tI5uPFpZ81SVaLfOj+BKmvRef0LnpD7ETtdEARXGk5YH
# DATA T55FtGrIGZVxvmhRM6aIgUf9Uxj5mWNz+slVtyJz5iT6gpi5vxPU0ar/aG17Zzv2liKpbpjVpKteiP1ZepfegdV9n8pNj98VHVMz
# DATA 7jJPjNrj/aPeky6fbLksdLuNhoP97psyAb2hTns1OhkgcEJX19iDrDHtAcdhdMGYQolj9saw7LWTL9eXppJRDZvRxdooOpeOxmML
# DATA 2SAJzhVgeyZ0RKCYyyJruUgVuE/IQVuQR/gTyxlMP5/d9RLBcbWG7xsjoV/ePxIvFvC9YgYGuJXKTTzCW4fW3wcU9bWjyWRUXdBA
# DATA 79VbixTqFnoYplkug8pYwwSHdEi+hbpkttsCpDmz43eN6MQqeFYJmk/K4Jc56lJwphBTUX1SjRqWO4iqqugo3uMR4gKJ5w/ipeXX
# DATA K4vif0vVM7h6jiEyrqaemA68ceaARZC4VR4P+2nuJW5Jw8NDCmw+izvjHqYjJiNlWeqAhiOpPzyLj9vPymB6h4eWFo9JB/mszP2N
# DATA b8XnbgUUc7p/1N1/H0uYiLGDrsarj+6jdCmoDnkq/nvQBSSFGzzvejBgFBbQ2Cpk5QUq80axIrjPoDCu/a0MN8eUqOPK8P23FqtL
# DATA xWJlH4EZCkXnCXGLkRNEgUKigabfQSbPgc36guBtwKXEhaVlCkYdT1qj7rg3BE+6eHkxic/P0zZXGPGGnCxxjJsK7AFHO/pqW6jP
# DATA ZJC750RE0+LPM0XH66bxduC2jS/LYAmGYFCpsy21CdmfrTfO1BuiFefqLWgSZM+BydL+htwFLkA3zZUt0pS11kLScVVSzL5c3FnR
# DATA 66BhYJeRZxYToIvV5crSUuW7QkQZ9QbdOAdTUAZPGJ0HG/fr9x4/gIePxfD14Nw22R/VFmMcRckP4jcWq28gw7t9+1ZV/Gd8XTjp
# DATA jJCKZURciN/oYUKfsGooMq06HiqZsgxhsNUF+Fdfo5GpLrAe2PJepzGTTaCR0iVJsjDLwWvn03gyCVNlKUyJw4Kr3v9m3O8c7mX7
# DATA F1cRTKXgU4pjwnajAPx5CXSvaEFW0Jfzl4DpSfUINDVqmcrQVL1/Dg1qZ7pGQR7ObN1mUBGV2yZ27kY2EbKoDSnHaM+YvLzKO/04
# DATA QVAhmdS3sjI+PIHVuol3ChL6DhQGrZaYvVaraLxZEfTdavMrhVhFuAPNEupyrRErfXpZw0ATSAu698cE5TPhQw9rMrT95WTcVXy5
# DATA fDLu8x0+DZQBmBx3MBCr1N6t/CnxqCLoheEj8CRZ5qBVZF4nSbcMfEf/opJINnIxD+RWGMJsaGaMTLkM5Cuehijc2iaqwKQDjCFd
# DATA mk72tgNRjBI9IgemJty1hsgeD91j2dfesZ2GlIp6hmWyVYU6RwYUE+wh3EEQQ7XrsbiToEkfn8U/8HSiEafgV8UGUwhSiosygV5r
# DATA nZPjUVIIAoxjuaThwK8Gnjn+Nvlkd5AI8mq1k/1ejyGmWZbvZ7WwG1uKXzS648OkZBMzgK5g+jo55mLw9BV4OclzqWnEqkVOC0q2
# DATA tgt8MVFz5banqOZCvepY8PTQS6D4aUPM5wX8rix09FKq02SgU1PmApd1BnVIADDV2stMuMszMupzwZvdUTL0bTTerBy5RKsMtpXR
# DATA IAMv2G0LXLx8xZpDmgAmYQ/0nKPAvwzCzGyH5O5u76XuerZajUWDSli3KYYvs1JlGQMJGo8Yz6sB+mchHR6JdeWEc2CoxbO7KzdF
# DATA I3MyK/y9iUWnzU7ehZhdrd6Aq47oC6aL7KpnZ0TTmmLt+B6IvnKGTmlWMX2dkHslpbaHmDbLjzK42RbPL7F29PbsAyd5dgm/F2o4
# DATA pYmisdjMrtAQAdLOlga5S7/5q5gtLX65XdWoRmnzJEs2LeUSYSub5DTmlhB1RcNaaDZqtbBJrRasw1aLWwRznPQOBycIrFiAr+1+
# DATA ZXvtwU5961Ep0r/febxpJpqn6/SnQAWUIk7FMt8SJ7FTrWvx/V9I9p67tPMniQvbp4mg1TrUol05QcMyfNIdjbsHvWcZ/p82VK+V
# DATA pleBGuZKjBlonjgKJ5gR3UV7TpdqRIsu/jm6+POLn198evGHi6/Ev3+MXnz44iNx4bn4+fmL/3HxaQTXX3wkHrv4+uKTiy8uvnzx
# DATA mxf/KB6F+7+NLr6AO8/x5S8vPq9EF/+veOa5KO7zFx/B288vPoHyX3xoPRfB/6Hizy8+vngunvzqxa+g8v8uHvnjxZfRyuZaWVz9
# DATA WpQFNT1/E9r1ixf/BAWJ6x+L778Rv56LFjgNfo4NFuVffHbxJ3wZC6i4p2zS4a6srta3t1tvr6w95AH5N1HW16JRn4q/X0BpufrN
# DATA lf4ZX/6jeJ4qjcziXvwaR+SdnZ3N7bIel1IkHv8ae/ELUeRX/P3X4jq99qGo8Dfh0XsOoxeZA+UMx4tfyQ78Wfz8UDwFU/QvYuDo
# DATA MWjsF6r51pi9+JU3Zuiy3npbjFXrEcT23AOD0doPV3bqOHT/X8rkYQdFu/8AP+W0fwUjIC4C5T2H/pKVBTsHjcBLRicX7y4uiqb/
# DATA P7JYOeL4+7louOix12BpkNQNx4Y6JPr1xe9e/ErMLdHgLGQZYfNw0HAw/8St+h3291Pxdelu9IPevdSG6fiAQLvSls7vxJfPoJ2/
# DATA EM99XsK7WP2XQJify9/PeRiRAKsR6LeT6gL7HHaftY9HffQG9BqHFMpNs5jF/0U1iFYJUv09EI/dMqzsUzGav8CKPxQPY1li3vjV
# DATA L3m6vnzxa6B0twCk0T9jT3598Zko5o84Eu2TydBs5Xk6U5ZsEF2oNIcW8sPFv4qSYZqeCy7xucc4AiuFJ/MzpEBYib/MWNbi6/+M
# DATA Lv4g5uTnSNtf4kx8IZ76SpDP5xe/xztU92+AnYmyvsDplVQmuNqvRJGiCXBX3BNE+VEFNo2/uf785X0mfSEDnX6zdSyKz93bt/Gv
# DATA +Dh/l5dvL92V1/j660vLd/8mWvw2BuAEVG+iyv9D5//GjRur3fGEQrG7ETspgRTOeWW18Zt0i92n0Za0xElHLwqTwKDt3jGeZ6U2
# DATA WP6mgkiXJ6/B+Ul+HyZzGEcE1px+by/iy3C4kI+MVWFapFRXTtVXwUJHcL6YowJZOpYF0lm6ZBm2WnQxKUV4omEltzgKDJKkX5iH
# DATA g0EJQU45LPeg3evDuY2ZdC0WksinwCMFr/s58kPJCzfr4iAAnFfw3M9f/HfmtsCqmVeyPAbCAm4cX8ODYmckkc2S4T5HZiuq+AiK
# DATA Ek99gVv789hFpjcEbtH5QiPmnoAfIvQFEjlCarQadEkc1tqjCfRmeDKBi2RxVKjWdwy3F8QRJ7vA/rCTlUXOGaEAknaFMK6kM6Om
# DATA wNao3RsXjobJhOE89K0SJQ8ypy6pxcofkLyv5JtsbxFvg29a7wlFCOFh1SiyyOoaUbCBmI/nOetVO8YenNj2ES9R7MwjiprE3/Hu
# DATA YHe8uxhPVdHSgQUFHyAS3qKlfClEigiFORAeQZxm8VHIHnhe+PzFPwAxgID5Mb4iqMTPMz0ykCSgVz4EwNLi8u1oHv9MbfC/+7TH
# DATA ogFTsGo8iCCy8aJvZSl2oiT3uSlaCpnjlyBcRo9691Sqv61uu4OeUFEydNkRTH33pyfgHgPO4eBCe5IwZq1EMQbbB9BQRRFAiwhd
# DATA zDF+Ay9OcZVUE3unoPAvqom2rlIwC/OB+Nmdxe+iMW4wBD8H+Ia+Gd0BmlTeuHsbHWyQUahqZa82RCnb2w9ltEkSdTBjFWKa9hLE
# DATA JABfoQnj5r8plgmoicREDn7WHQ9lVgMKLuHnacWqhFV7cWfYTQjfwFw2sXSEnNoTWDvil158dl9yBhubqDwepwySEUiMnwBbBCpy
# DATA ZPPfw1oA2qIT3fNs182rKF/xARgHXOWBvaJgcSE9ZmgLse7JoF3b3nOVc/Xy8zTDXNlnYDgHgYRP50w46n4Mu5QxooIbiCvP8Qj0
# DATA 3Dub5OCU30orOKEUyRJJn0gAxAcwCFryA/+mLfJn0sD1agTzJGEYkmhvODmKtrZXcMHWV+9vr7wpNihOkXMMLoJ493jYOen3EDPH
# DATA YFejk71+bx8QjT0iELcEG7PoIcRvmJkFShrJ18UtSU+jNqQ6IfNvklRlmZJfaodjo3Gv1JxKMlflv3m6CL1vwHYgpuFrIft8hMLO
# DATA R1I3hgq7kNDz4hfSDxPMtcGB0qsFLesd8hJwxqrS6YIgU/BSGYmyKvgYTHJrMmwl4sFBJylghTI5WI2Sgy01IfWkJIzKYPi0IGmj
# DATA cjLZL1bgl2jF8agwhXehvPdFhHq3P9Io8BE/JPjBWf2f4LT+Fak3n7/4R1RJfPjit3YWpMAeqIJIRqfTBS7D8pUme+lt9XJiHE9n
# DATA F0xZEkPECepYiKGMROEhGQ/nRnC6+F80dCgy/R4blTiyF3IUJXsZQpZS9YgB/lDQ8JeoFflj7DU94BMc8gI2XvD8gGHMgK4LMeTI
# DATA 2j8SO05l1D0m+1HvCSTshJ8soPQ7Oh+V6f6BpRjWE8pDKWtdgNsW7MlMeYov/n9Udn2Km+unlqAHAqAtz5oioTum4vU/4eFGjSrK
# DATA iYY8KzooEdJHlnxGrfajhgNmExsfEARIMUA/E2seB4k4g9Pn9mR43NvnutyBU+VYthA2f+SvVnTNDTvNmiUDsRDLSlKi5kYykI2z
# DATA WNmklx5K6nV75PTTjUKzH0afJPm8TIYkE58SqiAkReIDulgnoO8cwRqvYfQduc4jDPFB71ktrkz6STkOzCbCJQ+TykEHOH/BrCR+
# DATA uhejYUmw9G772M2aBdfYcOl1zHjioH+SHDlhgFBfcjrYL8hnRB8Gw4IRzT1MlE8+TToGudO6hEjFvtEF5G4oMabOFfNoBZuXFI67
# DATA k6Nhp8Q4CA4Cn5minB6wostkJnLjRAhX/EPh3Vtv3A7cBn4W/Zdocbj4+utZPPb++rbZ5qrgBWIr/4MydhhHP+Cma+trinFEaCOQ
# DATA thJkC3fFmcrBHDNVSRVCWmFXQw0pJjHUzFeJdcBOPzgsxI3OIGnuDuKb2E3DO0POV7ePGakhCYZyWxXvKB+97vi4N6HQ+8IZ3Gnt
# DATA 94cnnYN+G0z6ox5ZvWMEDKB5Iy8E9RAn/KF3D/eH9Bq/paYu5VWZAoLaSQkn3EZ0jznJUaBxIAYaiSjM3hjFKnnIqAkkP/W0kWz7
# DATA CbqjiBEFFsc/xvxD5e+gQiqYcGJafomLfwbiUIZboiKxXbz4BxLgv0RDL+4/v2MDyFd8oBM0WFbqs+dkyYRHYgcZzoT7k31leJ7c
# DATA IsW/IEl/evGZqAwsVh9qA9wvcMMzFoNVP7O7y4QQWWyXSoMQ3cpPhr1B4SA+e/8c7OdPwEufXFFK1vDL7B4VhFXE3LvMa8DZ3JDa
# DATA kIJKkWQ7OQTBkBLOpmKwgtnOj1iLEQBqJAYdxwY0ZOXmbrl58/v6SsUEj2yeLZcgcSiWNl18SVPZ0qLRPP1IcAb0b445QIJaG9/E
# DATA vzdjjIVAqpcdMdPE4mz3E40Oau+5unDvcfl14Ul7vNDv7elUwAvi8oIlF6Y9ZMiKMk+Q4qJU9U05UzcxACS+KV67GftxIHYYmZF3
# DATA yNV2GH0TJSekjs6vPXF8xKKbNWQpN4GLEXVjscW8zS1PTZxkODGZZw0zSEa6xdMagdPcWKb6EQsBS9cp+gIkrPOotPePu+UGEW+z
# DATA oRBPASqIC5zOaxyiFVwHXR7+BOfEj5DZ/clidtwmEguosX58udZo4xOZGu0ZFpPigWh9/gSPqJ9HK6uP6krdm6DRW2xmo+6+OCCK
# DATA SSSdybPu/jYmtfnpyRD8GyPQmXTQ13F/QrqZ5Kjb78v7pD8RgmB7RLsYdkTHSO7uAg3tik9sRE7eoIs3zGuvwbXXXuMWGvRByam4
# DATA wfw3Li5IWrgZyyBCO0Fq3Hg86E2ErHHfiITY6tqGtJ2H2+YZeXewciBkmRpHfJWHICJ22cMu4nBprm138G4bdovgs8ibrMZwSI5o
# DATA zw4EEgghKTkaiuceP2on79cWhXS3O1CjX7shGB2N6c34xi4oiXijunv79iUGCBdPruGRA2MMilhXYtDafehTYwdKEm9tDFbbQg7v
# DATA tMe1+bL4X7R4q7R0p7q4WAU+ZXV9SxCW2Dd/1u3c7/bbp9vd/dqtu/DUJijlEzgM1CZij8Xy18iy2aTR7Xbundaw8YkaWGcsAqEx
# DATA l4qKyRUQI7EkKJJlhCo9U85QQAcYfwH4JqTemxypWM2xlGQNX9WGEcphaqXFT9YbWr6stKtjIAtlerPCRBKGClRRY/AVO23muhj5
# DATA USA3lTXOvyllWg6erMnMyv6TFuc/GeOguG+B0moUDi1x3FHVgBtuzK62q12R1uV2xdJ3tSuo8WrbkdzQJtMH1nNXHp1aTtNSVTe9
# DATA GtNVfbY6DRIyqjZOoO2KFAZFyXwKbVdMETpcsBOeSoKm2RMWNc3yL90NIu+qlZgXxk1t2uIr7YQhR2EGkzSgrcnFuUKwiv5ZMYVk
# DATA eN3Zkuir0Q+63RFaKiV+USS3YjxxQ07vwX7/BNDOI/DM2BtO4iTqAxoBH0iSip8lvRFP+jKIlJdl1RhMazVTsCd3yjSGV7RQUOQl
# DATA bz0L69J8xk6XSRsBD5MFQhlWNpGgayRhnvSTQD53ll/AT4kA24yeoOxi3YU2hzCegjILmRe+fvEPdHx88T/JMQMPmGichwOm2Jmd
# DATA FEDkhi6qbFiNaRbfNG9BS5o53MineHeH3ath6/Y8rS3FyKW8r8H6/hMCLMEErqwiI5FMvPykB8cVgx/olIMSgaQb9YeHFcdlP774
# DATA V8OxRYxoVRygDL9GhOTTuUe71Hbdc9btxqZLDDssoovN2vpaSTtUiP+zuR0idqEjNSOVWrrT5dL/iS6KJwdPW4cn7XHnG/QCzPb/
# DATA W1q+c3fZ9v9bWry1tHjt//ct+f/tdMG23R73+gD4kIChBfKGMg7R47ffFVIsZtPl7ahE+vfegJLOgiViTAmmT7NcAA/2B5P+DP5+
# DATA ydHJpKdeoHiZ2TwA+TdgF0kFFzrsUITXFL85cvsLe8eJzd9xlLt9J9vrojt4Ujubnx8mMkmA2F8frrZWHqLL/Kqh8J3qZ7dFHo3G
# DATA PgY+Yp+QVfPFh3Da1hEQn0ubG4ZjiH9/CxfFK2Ja34wC/PRACF1PAafq4mPwkcF4gl+8+E081YdPjFnL2A5lPhAJQXjUQzOlMcib
# DATA aLux0LVspF+2XsObladtwaDlYN+5vZgHUJPenICyegAtKqYnFAhUsrTowewbjd+hp+rPRjZanS7s/V6/7wJJ6lqyzGm2IY1OmVrB
# DATA JO04qdppnz6y9dNgikXr60eoQwdy+FIFCAky0Rbul7DkiW0maMkDoxqZv83yscf5rH1/Xca+cXdvOJy0JDstiGErsYpsfyKOR2KR
# DATA CYlm2BeSTI1VLp7qtwxjLUsACehk0JvUUhU03ouID6tVWZryqN4rob0vLD+MnBTI9edyrzhuj99HzTq9RKgvBJYRs+ZxB9HyxHCX
# DATA 0cHrJ8M9scBFpwGbbzR8Kl7qD5MEhq/fe78rFZXiLDYZtwdJD7Y9PFi6mkcxii+vdmROAFNXSlOR4UThInR2b9EMMWpShwjtUapC
# DATA UyEWQZ6KTo+ysk6O6uhHUZPpPWgEi5TWaneQqje0SzQ1hwAqx6MiCrkRcc5csRe29/pdQ8u4OUwmtYWTZLyw1xssjI+j8kHkNcOq
# DATA Jk1Fh4hQ5RM4ABlqOkNbiR7xxoKKKYW6IHs46kuVmPcUNTmmtVTBPOfWPFErIW0ECk2yVunPw1sZBflWmTinsAIUyrsduUGWIgpa
# DATA Fk3jMISuGD5xDudfT496+0c1kpkq+KMkpTIzcZh4nZAFMfsUSUO8lWJp4qb8BiCM9p5OOMEHT8VDWEMhFj9sM4O44O3gXKC91bND
# DATA c43GGvmcRMpp+v54eKOCrnwJbAeUiOQkgbziNOSWhSKjXm5nRomB8kK87d9DIhU7Pn3N0cifsI+U4GlvSunZCMf7M8UCX3zFYyht
# DATA IWp4+UJZjJH1iCBK9yFxyZ4JWRhrSNRTU7rFEY4O15aO0h9jt0i0VBfBcdMNLKaxUI4ffkc6vaQ9Pm4B/wUPCiZVJDp7DyyGNkGG
# DATA rBaLMUJNW2DrC2KXMutfETxGli9TyYFsATo3UGFIIbgSrUQgxwkOJlFSx4C6in68oKroRz12wDdYRseFvN0f9vsMsFQu426MbSPe
# DATA Xi4L9kM0V0NcSM3oxD3cYSCtyEhQz2ltZX//ZNzeR9vFEmjLaOHobOSSUzWLwdQZcqUZL8BEGG9MWz+ebGNoNLGx4tx3LMbr6VF3
# DATA wGDzHDzW7vUNzWW4MXbrTZNqBpfIuYrTSF4vW3QLZy/kn4vF+zmEv35s0/bFp29G5J+EPs1/lBbYVBEG+QHfkBe/hiLATApO0egB
# DATA aYHRqpVRKNrjZW5JjB2GawAQ6pRN5xvHaMuJRBZ8l2kphjOEOGDXVIu26gBzfb++lQv8i4uhLiUV/tlYqjYVFpW8Vl1qgtoVUPbj
# DATA JukRzfsmy5SlMsukYDEuZrHpmM2nib7a6e35xe/QwR2oyLeMf6G0/EXPjS9eENPuCOjgQ1DpD/ff985l4AiPECYDPkGKXxut1a36
# DATA yk70Af3Yuv/ulvy+vvH2xsOHG+9akgqh9wuxcXwyAigciU9yMIbTi+PYilj5DvjJ2vqOiX2SjYXi46HINAD6jdbag3VXafuD7une
# DATA UIhHa7KlhWI2JMtMrQojtBijwobv6cdSmCZjzEABJk6b4mIB/inxFQBWadV/lKGZ9mRBDUj28hYGbzAzwGJiJcSggCP+w3DWN9P5
# DATA 39eIhvDiHzDihnhlWBsV22YPczkZho/Z7BkZYDdhk4NZqzI6mLYLDOb9J1Sr/SpVhxbooJQo4r80GwMlqim3D8EV8RsyAWTq/5cW
# DATA 79y9fcvV/7++eB3//618Xn1FHbwhA/nodHI0HNyau3HjxkNO3Q6ZgIhKpJNaBdYJp3qnNO6Y4QDh4CCvwXh4cniEEqGSmnMbBo7a
# DATA CRgE1M/j9j5ZCgD4BfUYsOXQTdD7AjLLFsQEJ5N3BGvsXwW8gBAh1XdwtZpQtenGB+AZlrUBKzsZ90VdlTG1TtbJjS3Bbdg45lQD
# DATA iPcYtWiHB8QmDt5hzPM5yk6OBnW217fQ1V9IckaOhLnVh2twYsI578MEk8pFShjx3OrG+o4QxOpbgLW1s7XxEB+3xRBQpo6H/Xhu
# DATA u771w7XVun0GY5A6pBilRpx7vL6209ra2NjRsk3IWWxu8/EWpPCARKQpZZafLImad1Ye1LcxRAq1GJzdpTN8OkBFDkZKUZJJhqGl
# DATA rBcxp/Y85RfAmaM3EFPJoLW9A3lnX5DzQLxQnHu08qPWw40HrXvv7WCVRti8UttSCqnx8FCMdcLZccZypgVBAYYiotmXou4THR4j
# DATA VsUmhE8mR9EemNjEOhLjMKJnkhJn95ByqRSjEzwmt59GTIYyEhzWGJ3fiOJqoNRs9SDjI15gZRQdue0EG1YeVfRwgeWjELN5xhdY
# DATA bWKkE2TtDLtwiPpkFnPZCKl/0A+lKWyM8g67MhCaJ1qUgmOik/pwDi2adcKRhyNmt+Nrbh4j3fjZfR5s1be3bbHb6TDlSJHziioF
# DATA 2S8n5+ZgCGoxjACFfwqB87csxhphbTVgyQeQz9eHk7eBHJxoMqOAsxhHCf1zKLMG/kV1arezAhjfokVwokZKAiR1BElnKJfEgJIX
# DATA 6+RJb4i6OFlBg0tvKvQCeEkwC7GkupiGBniQINREakMAOJC8mgTBgvlQ+0LBwnsq5MtEIRXQnFbAgPysgDVBBK11VTaq6Pe+YfSi
# DATA 2ZAPguvTcftZYbGEU1F2+6JHpln0iqwQZ6G21HhE7ddqolR6EZcxziE4pUGIwu6zxcXy7rOlg91nrx+IL989aHLKNHy2KM6gy4vN
# DATA ObsTPDHQ7kLg6s2ocRa39TxiSQCjT0yEHhS/8e95s9goL9+uunVwFsIVyjIvCpoLZe7DnIb8TsinlUpxuRv5d1UdhuPzAtsxHp/z
# DATA NLXhVK/B9TJ9gTo8z1io9glDnSlMDyvpTVVMb2N4pSPZiusOFTvrSWkvRv0uR1vpARsdIUw6e3/yIzEPMOzylKBbNcRmvT5X9azc
# DATA kG0AfMMzWTxvsqJrorrEzRyLOgK5/GCT5iKtRen67wFWKzF1wbn123hal5dp3Bo4btVmME2jHgJ0Rynwck9Ojguq0AYW2MwsWzCH
# DATA wlQeUfRTjaJzhmpELVqsBl0+3LniTGB9NCmC5UX5zHV6yajfPo3aGFHXhtwM0Y3FiMEGblRc/4NskjW8Ar1UtkJUNUhZbx4egcqN
# DATA ZA3GCvI2IVnfjJbkjVUx9MB3+t1BgcY1lMEDSXd7ghk1rGc5cR2TPx6wsQo3rVN3vE/8bWlxMfAOEQA1bh6fWTBrcZuUGNuisWT0
# DATA ZUq/IZllNcxCnUK7/fYogRQnOFviJYsqC0Y9B4IckiOqiOShp0CEwZbg9lX0egAR4cfQkC1JXUa98pK53ftbyrlg5/t9QQqWPGQ4
# DATA WUplsSAWYvwS4aM/PGSmz54OvOdCzlRIVRTIyCm5Cqa88HNC5o2uXBug471C8BLF6VJyJGObLf0ay4BmuhkVfn/QCatX393aWH/4
# DATA ntSpWsrW+o9WH2YqWz2EAiWKAZ/0s2RWXcaqnoegXGg8nBKs6DN3qvTkVQiuSIZdqstWglHy+9V3KHg8ADggn7ES6KahIogR2e9D
# DATA CuODjusHZXAprVo96HBcv0+XLaTuAh2A+GwFcR4THQTKhyOSdgpxA2QEyqs3GR/gDh6/9l75tePya52d196pvvao+tr238fk2lc5
# DATA PKY9HsWIJnol0DkEUmbBL6qKvCRiFVEbn0wOym9ANCr0PKnF7OYhZRBuk/Q88rvFaExMaV1jfdpEk4sqVzY36+v3XVJMdbBSww0a
# DATA VWpp1XWATxn/mCGoyTYkccWVchryaCnPDrpZzFuyOIFDmCQg7sGRKZvCDCZGeeckupXHyuSySB1iHJxUTsgM8NsdKV4gcMvis8yv
# DATA sofGFGdphKTSxOgdurtpi88VcXbrHA4alcfrKz8Uw7By72E9TmXBsi3+1EwzfW3dN1eBpHv9ex0x7fM5Go4lrAgGPdmzfCx4AEMg
# DATA od8gYGbQcwG/QccJpbLdWtveqj8oyEIk1kZqFEuOUdQngJPBfpsOGmb5DPVhKbZsoxy1Pul235cCjfd+2X7f6SKop2qyHDhtFOyn
# DATA AzSaasDJ7jEFA+OLCsNB9tssCdoj/gVj8gSd3gp7yLMby3RgUU80qvDYWEhtHX4EBGB6CFy/uRwGD0tn9Rmt6Q46fJKBQYZss4Vx
# DATA XIYPMGpANIia8wxKH/2g/h7eisnzXI/zXvewNxikFHSv/mBtPXdRgF5AbYItHwE9dOmgfMOb5Gkh5ILv6bvymkOvPFBxY6t+f2V1
# DATA p34/MtrQxD1YPNHgcgHbqcjqC3H8ETwq0ZhW1prnuxIQyj/HWgYtOr02KI+JPH7PqgBQxycz93ItOpM1UubOkuKMnJdV/gyk2mMx
# DATA h7IQGjxVXpKHftAqQ1WYO1HerBz2h3uFeF4qNRrVu7dBX4QPqaeCNSdCQvHevrWsocOoShA/ufIMbQKCuNiqBHzHY3WGmRXfoSOP
# DATA Icbjth7gd8Z4gxsJmTWwiIbxerNYvPKDMoyF3oMMabzXzRqS4IYUSph8qe3pZbaotF0ndb/K2IYYn2PSG5x05wKBLkYK63T+n5N9
# DATA mqcjQktF2qwAc4ZzkeB2P95N5gtvVbvPwDi2m9wsvlVgSJhW00CPac4XxYM1eLgyX/yOnbUajDWVR8VqWOejOStxnw+ATp4KUv8A
# DATA +coHLOV9oAMjPwCMpbfe755+AFsmKMkgZvmDpN2ffNBJEDoAOtNYamLNaymjLJcYPbzcNDzeMEX37o3dOC4GXxUNB4UIllCM/rYW
# DATA 3a6mBig5PJXecdeUJ0h6C4aKQRSRIWgzCmfUfkR/wm9wi7l7gC8QG8ANyGn6OWJG1sTVkkR6oRO9sRZpv4E/yqee6ioZm1BTxqDw
# DATA Ni5V+IW3esfFQvtkciSW+M9QlSgIpVGtNYm49gQBdMcfiIns7ReBxna3AZNmHO8uGWWbm6pbQ8x1iMIaNwTPemt3zyJOcX27vrpV
# DATA 3/lgc2V7+92NrfsfYLqXD3jbbL0l9s0PxAP36+s7aysPP1jZXKNrK4933tnYWvv7FUiLVHQL5cpUZ4qNH++OdwfNm3E8WwemCxWN
# DATA 3WR3uzn/lqh1mijzwXeKcSlVOMhqxu5e9/TvjE6aEFBpv/dimwayyi8ALI94vcl/RRk3K+XmfHVhAYYuWfh+tXmzSt+aN7/vjeH3
# DATA s1v/bGlvt9FYLL/VnG9E5QXx7/fL/01ai7z3JKTX/lF73N6HAGsE5lG/xHrCJ0FBal6E+IhJDHKbYFL6bVxMt5Yj8nG0brxSi5aW
# DATA X88SWZVAd5+PixHn7Ewo6rudTAjJvRLtHHWVwtZS3ZGmEjxHCKsd3SoqAMPH8qCtpZYnP3EUll8pc++EdMPwBkCOyMbCJfn9nA+3
# DATA fUDsnbSUI0qL/VQK2gK/RUbw6PhkAt7H0UN8BTHoS9DOgWBHE2wweE+Qk4D42Z4Q8Hw0aR8apvfRMOnxUVlHe5LIs1V/tL6yCimn
# DATA tuqbG9trOxtb71Fe4MnkuD1YUKg3ZdVc136Wio0m6HzB+Q20qZqTzyi+VX9YX9muq2hPadZjp5WCVjzFMhGT2Okqh0IqOdkDl9oF
# DATA rHHhTFd8viA9gxZoLt5Sbh0tdN2onble+ueGEzzhlCW1s3hlH/YhUIuAAwcEpAA+6pNBh6u/iRJtCTK3i3LLq2wgrIJAXt6Ha3Eg
# DATA Rjd+LKiwvHLIebH1FJjniPic3jQcP9l7p6CcPIyUGSCEjbvJaDhIut4JlK+TTLR85y57ksARU801bH/icbCK6ycuNYE48jaaCRRs
# DATA EpWxDavcuoB6eRmKEUsB+4jFMKpH+xCVWpqSC06t4gne+tlXxCHzJ7sdwdPlP8An24dOtObYrrMzbh+AraWXYHmYWtN7aCR2dJma
# DATA 2nryMh3nvA7QF/BCt8K++BozJPkkiTfVlJkwBaLwqFiDIrZc/Ft8SwyPWfKUTvywvrUtpAalfBvjuXtyIlh34bg9AkRVLk+CnkMm
# DATA L42SNDgtwEtAp0u3X7/9xq27t18nSwZcFTsRFnmZtvDYUZNuRoXFUlGsg8LtqIyrg8rVYbOWO00102ITPnYFfbpREz5OARRmjR8H
# DATA CONyBuzcO9YqRlxpiaqbaxi2dyARIVMVy//G6rUQ+cNEk3/xmnXxgGMZPKzsSTETpYJSGvn548dr9/lVFC/wa86V9V8f17d30tuV
# DATA iEsj0w2lJSPmj8WuI39xklsFBVyd4v3GDhABJ7A5A3db/LZNZKLPWbqn/Arxx+vbK2/XW5srO+/EVovy2TXlw55V0/fq02OmKEkP
# DATA lgHNStdQe+yiYenn0wGxDCJRRZVQTeVaMo2K1PfGYtNR+lGwKJrlzPTg6o0i8fWVzc0WHaVQrA5hfIGncy2injB8lqlPUooaq29G
# DATA CAXoIWyV6491rTU4QhwAwufZ3dvnUtPAGga/S1IRgDC5lAfIAJBlNkJPg9711nImET1a295eW38gB4B3ZdBSAObrcXu/Mug+5eIU
# DATA /G8pYq/bknS/riRHbSF5oDTW6R2C6FcM+I6l031JiO+kdK1S9ecOircsCGiqYC7copfHgGfIkPoSE0GQXYwVMnhDAg6CeyCGauuZ
# DATA A+cVRB1jR3bBSRgTsBA/GfZPjrvgCNywXASVd2QDXydVFH6D5E1UYu8gqFwpGEsAn2TmTHmc4IKUkRA0EV2/PAdsYDF5S1cKFN+N
# DATA WzZWbuTVuCikkuVmsWloetQyFLN3OoKDV7zXG5gQjwQIx8ymqAEfq36V7F7dgjgBcR9Y1flcyHvB9DKAraIhG9IMRW9a9M5VtR5t
# DATA PF7fgYrffri2uhNIhsbFO4Y7nD2p95K1hijd3lokIrBRgRwS1LubXtIqP0VaAvWUF2EFsU9fleRS8GlHF0ExK70OwhGwk2UVzbmz
# DATA 5n3iqeOE4bKQKEZNLP889wFfAXC322nxRoobQ+fkeJQUpD26mIpqwQHbhSmYr6AkEEd8IGzIVRwViL+g3kC6dUp0CxcL1wGk8AFv
# DATA kx4oJkyMWxUAw8EvUfkemt6NrlF0Rahf6AhCEbH4kjk6cAt1HF6jALwDqh4OyuyZsDvgawhLa8Px5se6CJGujrxYiDhgo8TB5+7U
# DATA eqkjNbaAD5VRIvwIQwTJfl1haMTl8mD4VHzh1sxc0phGKrUEeShAgBQhwYJOfnLKAqMhuRgaIADABcyzPnCsU5X3VPBC3NTelHQH
# DATA MZ3tTjQB7BjaVrttsWXjcCsdUKqIqRIPpG+cGWkILFFTyqYvJWBKbE2qK8CodFyGlh5NsNdMwUxe4xEX+0DXlBuzxDVu2K3l6Hs1
# DATA WwCqRbcXv3tXYZYfaZsC60YJx3h3jBA7qA8C9/y4WfwLkptkygZfRlI+mqiRqqqY7FarJ1ZsqyWa0D8g27IZsSwuVtLJTj2ijzj6
# DATA DfOco6pDkQvr8h3hjXOEWaa77xmFtZ90ud2easIalqzy+F0nPkGHrJO+tOO3GQ3aNbfVrsWd88k73u49GdrF0LMgBICXNkU4seE/
# DATA UnZzekqwVtmaMPyERXjrGzuttXVxEH8I3mC6aqkmopIbMf8OwHR4T+hhAYcuJhippgQ3APM8PD1eTOHOgTN9KOOUPGDiwBLleD4A
# DATA mTFiV+DpJO0DkZwWqb91Q7bEkMQZoMS+fmPEwUApirhYHfaWb0P6EXg8n+tWWN3hDmrqaivEUBX2D6fGDXMJDz4PxTc9AU7DsmeB
# DATA 6dhyQ1SL1PBF1HSNviz+UtdAnk7kbKWPiSOMYouW3zUkxCHHAijCcWRynTzgA2Bx+eYGim4IcR1DusIzxLMkyrTjgDDMUYzZSRcP
# DATA YDLgkQ54RvxRVNbvmoEEi6B4fH15MSVOBd7huDessSbjJ9kXoyYodKe+tfV4c8fiTKrJ2DNRCsGOCwmqqtoBSOFmYgGT8ERXzKQG
# DATA 3F117kB72CGoZmIHYHx6gGS4aSpgyjIujjg4heb83Niu/PBqZqL7R+2Bzz1RZ4wEgMgeZEIAhXF7nzBxghxG3kSdqcE404K5suS6
# DATA zfvgIHDv8fZ7nv/naSiQiryH/W5WAPHySIhvvZ91zRVI/S6GJiNUyn38k+bSmd4Rw9WZfDrJR9lc9C1yNqTpIM6saEltcrPubDpU
# DATA VQUXy/OFRFkyjhxCZj8ctzvdHHt7OodHhhPkVKJrqIQwx586KiSK4dNWp5cgbpkFteR1BEIIZTuRXUCFRFrH7YEorkM2LyTWqf3Y
# DATA XHlQbz1ae7CFLibYnbUtiyekrgH4mbIC6NY3Sv/sTZ5755y+eAx1YCiGOyU+x997axl7b/BlzTJx41Y/0726ZhY5HAYh65/esUts
# DATA WHYBzq71vYxda6b5z79jKEc2V/6ijQIC6ijMXs9D1WQ9xuRWtbCt9XV6VMxYRGNMXL2bvSYDEdtOfo1Uik1RpRAWYyZSIevUygjz
# DATA BmCABoChCc1xaEnZYS2keE+BGGrVFhWobjD60qP2M1CCAQ3AA656Dl+6B8ofVMql1scgdbCraLGvxNIpZMrqjrl+uNDrxJLRiksg
# DATA Oqj9xNIuWY4eIWIrXBKryiK8KYKZOC5u7bRUBBHLSzU/1Gku7O6pdpaconrgwXFc5pNPuXl26+75Lj8YiuqagYRTlrjVYSfQRAZD
# DATA AUCtLSzAJFuywiUFhCs/Ec7Emi+9iTmbcrE65YDpb2N5zo5k9PdADEA/wkwvTQS1LoN7oKOWkjFthZxUWnQLbO2Puxz9hBLJdGZJ
# DATA 0XmIhKID/oz1Arlt2A0x34LwqdtuF7CUMAtoqGNQk1GdxO9iQCBJjTDERSPXbs0cPr1zKbhvYwoNUaMYPvZdseiqRl/Lr3IMdFua
# DATA ITnkSiTel5J8r/wc8VLiW2jzUGLYy/BkcowKRLiqtPEE2NpYfbim++anX6UdV6oqEdcGfELjZsZsoj8EF0xzmVYurklTuaC+N8M7
# DATA oSMbzVPSl7BMcAoOBTBAnd6gZrx5v/7D9ccPH+IdkAvk+qN8U+pnSIR4fWlxMSyDZyzr1Y1Hmw/rO7jz20s7Hz1oaBkpT+hM6TPG
# DATA UV1OwukdmEwwTE4cIE8wAdOHSIbLi+9SBLmUYIXrfWOzzus9KHAwZzJAPZoBPKAca8yytpx4+sxMtXoY+ydw0EoBGUHd4N1FN3EN
# DATA 5gNokXaT+0nqenv9+MDrns6dxSm7EHto2pjUsDbF2NtLGB3dPqxAE5p6Jd0pGhmTEJwnqHSDGn2CA3yejhCDIjoVaICefrctWghw
# DATA Znvj4dMEkhOz1gKgZ4ACJt3+aSXMLdPUIakH/vSbuaws6YKbRR4BS4wYLmPqq5luJNYqYth69k7JoUUGbb5cNjWDUIvZdWKX0Ypo
# DATA 705+HqeT8ZgjD+EdbRacMUS0mFZsUJc8P885L+P2E9F5dHOoqpfYtZyda1STtNsNP+gfZBWumXjIBWEzZCwalHPT7Lcvzz2QbMoN
# DATA lSMD80OP2sjOjIkcW61CbzDohoJy8TrGiTLcAblKS0dr14bLOKAIWF7yQcgtwBwXJAcG9GZAbgmK7i7Ctm6ng7MtaisgphSMDQkX
# DATA xv31e8VMrVhQYJd5yKBiIWqtbaRomezxy9zdrGG2qC7QKP90w3P5DH0GsKxSNN8KB7jqqmZuMdf/EM+X1oamtPTS18E/e9OdFrry
# DATA l4yTuI6lQEeTUurR/PJa5xS1yzT2GjZkT9PlWhqKl9JnXtLSntXA1MZNQxe8VAeUYxPNOrjzyNl2GXa+qsB9Yr3+bn3LqejVaGPQ
# DATA VZi6KGj8ZCg62u4DP05ODg56+z107IK4PhmjCCFaoHWAUWmLA9xRL0FQGy8U3QTqMjkeoysoPEoJs1DNz8OY2C2Yrga4QBkol8Vq
# DATA Ga9w6c3UEPCXR/bKRvjKeWZIKTdD6a48X+nAFFKkS9dXrW13/VmZ9YT7dClFfKok8u2o39NU3Z5KPuwAU0pVw0/V2X87qnlTK/+X
# DATA ooLPJeNepUJ+ivMSBJxbD82khs8k4KtSvht698to3F29ddqO/tJ+Z7mwyTN01r3BwTCkmeew0iy4cB2JRAhAuctIjmbUc8N904QQ
# DATA 0q5PIbnilSjOsRWsPZ9OwlesOG+FbfSGWpOo7LCaUx2HmiatYuch63aI+bJaHVtj70roBgakXzNGOrx/U5SamzXaABHY2NjheByL
# DATA i+onWBD7u4171j5p4hBgEHNrbf3tjdbbYoFzeUDZxdR4kkAB9fWdrffMEpCwHQcuZ5poT4dJ0jkc5mY6/9vr087BYBCf7rmZK+Li
# DATA 33TiHsrt8/GLX2Ferg/hp+XBkHIukikBaxkwE7kUz6TcFgIAtK8sw9IdXbkqvIkRhTWIKswT8jNVY420zOpq/B7aa7+bpqrWIAPa
# DATA lIj0k/I0eqZ3NExAg3iBWiBhJCTlDk2vhwsH8xwpWg9u/FAmptHTdKa+nlc5sc2ZLPBchXiIV/heeAGf7w5uqBCA9HaEskobG5PX
# DATA oeh7+igUrLc4k6uPXJhwQNqqr9x/L56lKTMdyy5xPLMc7JkK1ORoVvlKTc/eJR2dTJCGQO3IprwoGxAK1J1pJ6NLV/9qdI+0ylAf
# DATA pdhFXPzj9ikctzDjUjsadAE3fkRZYnSepcrcVO2somce0FqYrqSKRj4lyUAJu1hcOhv8hrjzP2tmbOVYg6xyVcjVCXnmPr348sWv
# DATA I9pJZaspHUw+vqtPMHttIVmVjK3LsGJKgMcwNzaNg98WW06lZ3e5whIKT/tMBM3YHK1Ha9uPVnZW34lfZpY5sRJM8r9e/M7PlvoZ
# DATA ZkqFdHq/pBSC8ZRJnXpcy2PynCbqOWbXbCEvXHSqzofqDWQ78Z1+slMRFacW72bPcfI/GGl0XIfN6el0sv0LwpYBO9EIhMSZOYqC
# DATA rT5PEZcvYdjJ1EZ9o0bwVxEljY8ehCEDQYQRatg70d4pxZiOhr3BpBJtikGAQOJoExUtC4PuBA7ZgVJZ2QDRqcMSnm9EHdH+cAR5
# DATA zZSis9NrHw6GyaS3DyrMyZD2l32ZFv1SJvsUe3zLhLDPrwY1lsNU09eleZFH/uTbzDUTDofelHKF16fwtK9SGZtMWjZ3lfTs0TIq
# DATA rmlSMAB/+73tnfqj1ubK6g8gY4r0bBIHwc3HO3FWT4N5U401sIo7z6a9DAYdIgDHSP/6nayacPynZWw1timZsJVPvUGF1aXUezxw
# DATA bsCbkwj9cv4huSQoOE5JxftxLxGDcGiD/3gqpdSnVQ6YQe/ZNuIvFswcl5WdI0qJePio92xtULISYFbwJeRV9KpMD4DAAK0JvpqY
# DATA yhnQBoK1h1ec6+IidoMBRYOXonanw+s9ORmJVmEkiHqxGHgH0Fv4dFq449kkA2Ur+CjR9gLG3HNbaEg4f2ghnFa0aOYdIHZ4LMoU
# DATA xbCq0zOvWouQEAlG/VMZSyaWQAkxxJy39oadUxtXAx9SJ86APaI76LQkrmABnkp7iMAUC/EqQWiWARBDZsSUgIoBJWWgAAtisYQQ
# DATA i4i2EOet+mF3cDiREjcYs6Dfrr8pvq7fTkK9f4qGaRIxsAxryI9w8tLozwyMzyYqEw5Ai2eE25AHeT5kikZYARBN2+Nui9ECsDXc
# DATA W8ZHMEGJCSJB/HMPAYnx5IM1FNMtu7jvIeXdXrwFApY0b8Vvb2zdW7t/v74en+dQ8crThcxGCj6aD+o75G2Ld0jNDPliSY6Is+3h
# DATA umHLgGlG48a+cOEQ2Rz1UzqCBASfQrwASm4K7V9I9bPNao3SYkPRZIV1ymxebUsPu6kNleiMKe2hN5sS3mkhGxec8BPhdLj8zUWQ
# DATA pY8pVo/o5/Rt8fLDSATH0byzt4ZCyV+ydssdmaJgL0X7gcjjnC3b3Nh+2ab1kSMrCjOYUAsSOPqcu9HMJDEuj7ClVZinxdt2xu1B
# DATA ctAdl+uwuVGsIKvf+G1BGZVeIphjb6JVc4vR9+DUUtDPoMrSBsm9MmJmnE8DAZFmD/cdhP102lLMdMcwRFgoWSLC4fhMGC/0FXCB
# DATA QLwTjItnXLKt7pMeqhfOv+0lGyJMbOlLEicuvoX2PsVT/nVS5fKdu39FRAkzFsBw0KFh3wRtak7N8f/QoIZsS5PEaCtWSF7S7Wrm
# DATA J/vlS+0NqUROYuE1ef9nIG9bjfstEbZJ055t5iroOF2mtg4Ht63DAZju3t54vH7fPRx8o2pRq0HfJQ8epQCC5WT6lpK+57bYp7LU
# DATA SLpPl9AlufNojEVn2BLyIMDDWWdM8z7whPADpFaRjjk0Tb7XPDylEAGNVxRUH5KwcT2MBei8HLJ2uvfxZ2F62DJjCm5vrP6gblK5
# DATA WZ7lMYoeN6byaSIVUOSiU5JqGMJcx4eqwWIl0PVd0zGBFVX4p3UwxGRBmGC1B/7wnFwT6KjVAimm1Ypl1uNxgo4cYv3h98rK+PAE
# DATA YAw38Y7KtAUW0paQgfZbraLxJuQna7X5lYJ2cUTnzU3UgDPQMP4S57PhaLKgXDal5SZYmLnT7h8NAdm4RiDHKB5qp0kH2QBh0mXQ
# DATA qRiKskTCxGdlaEkzsxsyDjLzIVKeF99Mu99v73X7GffRzJZdBXiDpheAatOM+4zem/EE41JyIziYlZ/FP/C01D9BqCpupt2THttY
# DATA F110yW10860/g7P41gnluyG3ElrbCrYacoUAreikCqKiih0Kq+OA5tLMG/gWmTfwqxgw/oazw99xJvg7jrpERw/XSxRk4kwC8L5b
# DATA FQc/4Xceaf7Fo5pdiUedFqSbDeHqVp2rAl4RuljE1tRlFSvosCqHLbswc41llKjxJ/Ai/ux19NyEUOlJL+0WVZz7m+vP9ef6c/25
# DATA /lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/0Jff43EnHEHgCgDwA=
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
