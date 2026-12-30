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
HELPER_BUNDLE_SHA256='e631ee24e94ef5f4231298f612e4ea8555602d6ac0aaf165dfaa1e0b469a2ba2'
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
# DATA JyRG+nrNN+8SFTbaDRzUu/N+8Lt/38b+Nwr4v8H9333QzvL2f+t39v+/df3fz7BWRDDz1aGLhSS8SflfLB2UTKcrUjjqfjoeU400
# DATA pic/TPEewfvq/vL1nOpbvFjMUvXl8hfJXH3Gi24myUh9TdLfvDjw1WqZTHR94GCBfgr9NZ7O7e9cMhjzE0729s/w1osyh1nFe358
# DATA fHZwgskZlW9mP/RPDl4e7e2/Pj0bfnHw4tXByenwy9Y30Ozg6Bm1+aEPn4brWu0d7X9xfEI3mpOrFk+ILUYb1U+ntT/mlsPPXh89
# DATA e3EwPP1iDxjebsW+BaTyo42a9/zwxcEppqNU8hu8wnmeoqriN9stkXeal/3maAn25cUVY7HhO9qQpdsjJ+pTTpTolpbtrVz4tuXl
# DATA DJRTcwsQzq2R16uAhadaGyO0lDhK8HfHOqYJWQKa77QsGCV6QmLAOd8tUwp/Fz8ZftQeq0rNe7n3s+HJ3ldYWr7vFtGgR7jg8Kyd
# DATA e5Q7WRZVcbFVXUOszB3FIcBRdSpiSGSInqsrTkZ8uUmdCFyXqZPbSqxO5V3Ztg054ksNMKNaXZYr74vwHr6J1W3LO97aonQVqjWl
# DATA /lP9dGfTOv2A388bmxf2T7WPa59WVIz03jMOcn+BMC+BShdnwnz9Id6QEKvrPCRRE8M+S7o6slrZVIdoKPdinPARseVqDpsXa4xj
# DATA aAUjvFJ6EesRJRmgA+s5cuWYaovrFNW8+6oPqLObBhpVurNR0V0768gw4J00CR8dW9iv4K2/iOtRmk6qplP41ZqJLpUNpEKbTtDJ
# DATA EmHXJjB+rFaRd2iIKU1V5pE1/yd+677FeKZv5pPlGKfpMl6YM0rCa7HoyMwJs9HXurT35Ty5TFUGz5c95LaNeBZx9g6w5QdzjA/N
# DATA 7UxlEKqFInGYzOTh+c4mnurB/i8YJHxeVkIZwariQzurCEXGs72zPb8iFRTtjYEP9/f2vzjwbTlAG0R977TvaC9gv7XaY07Wv57F
# DATA b+d8b4gzS1+uKjLrgfNikaUr5TARUGbhvWv9Ui5kNDqGjBXMQlAgXH7Ey7nAy8PnVWZD/ifMj4Q+FcQOjcrbOQgtUq6dN2VJqqON
# DATA ykbtvHWh2SIVh9LsTie03DMACBToplxMbxC8zQpw534XP8NwdXtXmTrJgaqeMg3eJtPVdFcxecMhHyy4mT9aXsT/F4xtOu2AFcMw
# DATA J2U1CRZU08Gc8bcOnSM18gDpHNa9AsRX84MMm8XB1IxFV+Dtys90CqEqM4E+Ww7tkHAAriDPHwEv1Tpbpqk/wUwbl0rysk5ft8B1
# DATA MqqLwLpkAYfHH2D0TnvQ33oMrqSjwvgyY+ucG/asjzvHIiZxT7yrsBFLd2iLsKljFX8ThqvoWh13dF0pvHqu3rp4cF+9nmWr+Zyy
# DATA UdWOUnBXav/6EpahUzO5+O6ythwqR7tVoznI+lZDstCiC8fdai/cMWPdKdljlZ6ip6rylOw3XFtSuPWpQi6Joo52yjeksfvBzMsV
# DATA tqIqNc9NlVMqAJ/KKaSNlSMRV8+cEN28gDWGn+a3fwoafu1PRen8U9Y4vwGVsyZHRx8hDh3sIlBUM6cgay0scrEKjUREGaktsjn0
# DATA DiDfEu+Ah+kCezDVY74t3Cpn1oUbk5Oq3DHDgjnZmZw7XCq4mv6PfacR0oFi2N8SDiyUZ3ZDtpq6wzs6IBOAqtuBFCZWwiP4GNPW
# DATA Oi6KW8GSRVwpXhLKgK3VpSyZlE105OA7XP0dFmF0el5XZ+LTOrrIGZ0tlwM878rNHrlsTNIei1V67DNADofX2/hOWRpyX11VlESa
# DATA hF25SNi304uu+MtWC0kKrFPkqhnEn7lFXkGg5mX86n4+4DpcEE8OQ/CjlIuo4T6oOCJGWM1Hu1rgaEzcf565qO3xxeJrWI/Tc5EF
# DATA 6csvbXFMrfnISq1Qb17uv0TIXXq3kFtoU14paj3Jq6sZp3hfKeDOuuh0DfHr6/YKZAPsy5znkKnfQ2SmeLR+qST5ttABbiLrFdgE
# DATA yhdVZ42lVrc3qNWURq/li2NIKUQDw5r6Z+ZIt6wk7tGPP5aZKxh2cIy74vLrc4gu6M7xO0mZ5vR6WuyqRStqrWv59qoKXB9BFa1/
# DATA OoqjKKf1W0p1zm6UM+M52zFfge8eI7IO+ivYCLZFJ8YwDhqRg6/C91yiuXU+2LkoMQgdI5C2wXqTz1GO1DCiXMhXZP79dcVV1wsd
# DATA hbsS6fOLRE7is6e2Mep3xSqSIeuaXK18XbIP0IHb+Bz+g8eXad+no5/vJmnjM1znw+Mq910rtRyApHKGg3J95Q0H0dwfIfMO3Glm
# DATA BbGnVEA5s0yzENcwGzolk8Dh+XTBbmWxw2aQZGAbWKaIYXIFqYqDQMXyY7XABuUB6Yqdh7jaGcwBxNVtfhGznCOCOyURyd2Xuhz4
# DATA GZiNUulXv9iQ0r3ay2ieKNHL2MMaI08qZpyGrjzyzTf5nx/ngcBrxgskKnis5E+6oHCxRriwUB6/JV89zYyb1Jiy1A0dN0Nt1u2K
# DATA VjVP51XF52rruLt+zWHz6qqm4nOtUs2ieFEmU8IAhJRdDe8hkZKulvMVnRswhFl7gIb5HUW6N2sot1QGyAnHh0RB3qs1G6d80IiA
# DATA OQsWh/BLtajPYUOitzp/RAjVR4xY+LuOtlD3QRB0u/Cn7FgOZvfTkuP7dRtBrnSx+LbmdPxblRgZWmWLOMuqjDfcwKRyY0UFgmq3
# DATA qStqi9BgQaGrtuGiPmSfPei6o16+rVVDL/k5e0zA/IQjUew5pIIo2LghU1euL+1iy78pIs6IKbyRl1F5ngB9v92h/yLXbjYvVDds
# DATA v9ADPAIVzC5j9I7bkqyOL7j1JC1pDh0pKDCIpvQ0rl/OUS6xU6i9vZfWeau1o1qZduaWBV2wQnson+hPDXQgcIEN1l9qmp1Q7E7s
# DATA H+ftSokGp8gkZ8Bodwrqu7qnLw9OTg+Pj9TAXNmjwT7Rx7j6pFcpJMbRDPVbiVmh5WLOqLOsuW9lwrmY4LuDHmPEPYYV2m5i+6ki
# DATA EbxZmyptqPNMThXQNQvsEA6RoSmr4qz6940pcjgJYmT9Hksmtr2rXZGYT2O8kTuq07xbcmetqevWPNaFhgUf7yqFDjQTF1tvx+Ht
# DATA d/cKIMf1Vbu7szZe1brtASdZp3cwxKjudUL2M1vutvWl7ornSTnkggtArf8jXfyWu0D3rL39lk3Cp7YtA8h6dj/rqDmvEZzqRkhq
# DATA rbYI+wtEdgyZLbIUUz4bw6vEt7CGPynytoxN1blG0yPMX7qRjcscLaoGKuuON4ozf/O22eRIl2mzpg7QI0WgOammLk7S/bIJfM/V
# DATA X6IpgX3c68npPmXgmm4Acda6ew8VximcADeNy0I6a+svPhoNl/EsVpfdeLlbV4s+B32Q+l53gyo/6Xoa1BlAfe7PPgxYcgaQS3C9
# DATA AhUrXlxzoa0owIyQyAK64UulOJ8SRzLYpbdy1Q3Vw8z1JklKuMOe+pLDQFcwALyg68JSjamI5tLkMBkSaZSUL8qvddX2Cd5fP070
# DATA vfWkEGOuUUAchsqBqSQkpEz8jGH5cfJ2t9IQA28ToyDJYtfaQLX1lPUbOnN0zXEDp8gjhwkpvv2Y97QTp9t12+umptq/2nL3lk5I
# DATA M332XvVQXrRDaFNIE+2eGD+U3tRMTxqUmaacRu/oW+Pg4GeHp7Al5BuI8IOXr86+vrunxErhyQ/9vRndtWQFv/H6pvlqNEmyK9oG
# DATA Gcp6swfU/aJXSVbS3XyRhmCl4GF8Kh+yhC0Tr4Ap8JV+vgouqcQOLP4gaXpls/9NmNH9DAkoRR13L+FNXA+FcF92QfS/LqsqrY+B
# DATA k9d0uL5AgtMsjybzRG6vMPeofGRzEut3hVz9JtKzU1nGbP9H41x8KMq7B6SBLFQy7UoqwXByZGMxXS5iazPZvgZX9VjryRAioQ3v
# DATA vO54cO00JXpBh+vBtKz9VgoPpHNFa3bpALQOqJ4axggqda13PVAwIF/D4N7GhKVHt5bg76ObI019O3h4QYrNHyhtoKoZaERStQhC
# DATA oCFLsrZ03QFRoyflrzLOrXcdY77QiV3wgEsWKK2XmkqakGWg6aoHrK/yF0sjZpBYLa49XAiDafN/kSMG+dTb7z//v9XqFc//t1r9
# DATA 3+X/fx//NjY2TmKsUOVnqzldWBNHVmVkzuGWWtYBOgUwITSCxiEqG+PVxL6b9p50f0rX/xZJ+quR6DP6l1v9EX2unndy8Or49PDs
# DATA +OSQMt35PJKUgEF/w+VVuGgk6ZNJulyCSf/EXGCry8QUfspf27S+j2JlGae/ksf5vicpaGBlUOUflNziwp1xmZv756oq4RR/yQ9D
# DATA v0PPdx7fuEhItfB5tVzOs50nTy5BF1mN0CuuhzvJTeLOmawB81FdMBx33uHLvc+x/mDuHIT4kXbOm5vbweaYk39q3rODvWcvDo8w
# DATA B55iuCrQMk+zhKop6VsTTPZf5fcrzrVyhWiwuexa8qV/v0LBX1UIPd9qIc12dDMFBuywYDLEktxV3lKYTp4uKeOieNOLLuFj3WtE
# DATA ryG4/L4VTtBp2hgFwodcMPIw4psa83EHhVcr+mC6IDXU6pHvLmA4H7gJx7lxtWoBcgKLcBZcZqaC6CeF58/ImjZNvOI9itYbj7ye
# DATA IV1cUuDLXCvR4E7kIkur9vANek/PYQpSrG3s3jfIxR5tWqIadTYLOteLWCjIir52ubzB6cJR7nk78gzMnY+yFa3Oaxf2ggLg+WLL
# DATA l5dU9E1GStgpnQfemiUd5OLNYO5ZvMv5U0hGoOmAZilZTTgSXRlszcoPJlnK1E4WaCYuMfg9CbI4a+R63btOwR4MsjfY8zMqPoie
# DATA G+4Az57Re9CR/3PMUObfI+w4nozdzspXsHRunEDv4kOelmDvoqS4lqpgaW0cTK3HkzBJuGygmEN3M175XKvZnrGJjv0pytpZcwNo
# DATA 6dqX3fq5Fp5z8+XCjabxS+oID6G9+jEqwXUS00NWhXO5faj18q0PnSbCqRmucyu5/nWTpHRjmsJ0MU5QtS7BUV39eNdv5h25Z1za
# DATA UrkMiOmJdgqaRhBREg0o96C9R+YuGXJ87FpaQ2OxmlXPpaAlFunD6V3UOQVMnLphMF/iBdAyXf4RIyXqI4OyOwV1v9OsG8BrThaK
# DATA GjFbRtCa8nC6j0/EEaqHJYE1hmfooIqjTM95kkyTpZubaWWY58cGkKwV5CVx28iqj5Dvg23EuaPq5j2+b4svGXVCs9KMI7NmOrdJ
# DATA PIn4KBTeRgBv7vD7HPOVsbAW4ZClljLpEypfL6RXUXUWAy6sqAuZOylSaqlZFhUun7tcpCu6P0HNDIawr/xTL+q7s2VsMB0x7zF/
# DATA gcy7dw2ivTtMLP6YOnfBcVZE9+5eeFi1Si9yjU8pq/smjucCHF5+AMxU7Rv6zdJl8psIMdtuFnDhoFgRpzWkZVtLQmPmHlUgv7P1
# DATA ghM3vC+TW/fHDPDB/IRXch+BVVVddYGcJGEfoX1bbH7lOPVTlR2306E1LOsv8XXvkbbT0FFIl6lGeFCP9ampaPmVmnWBuubkCACu
# DATA 686DkEc5sDUpqgEMTereXc5M6XZlxw1LZFCh90n5blOVTpfAOcPc3nMZnjUkHeZDm/0+Fqfz1MSYxLmP0tWMLE3HEykNHL23ZGOb
# DATA 4S0tmA8b431zIAjvQSlv5rX4VDrGruQUjR19uO7ohLNvrdgrv3F+V/9kV2/6nbKSnCdaZgqKgPHg5ol21gtH9sTugt2MrD9eLFxv
# DATA 7wjavbk3HOmaASVc/MFL0H/oa/E2hvcRZZsYkWBbJoonMdq0T4Gn+FSEt67Y4RyIkFIHpXa9q+sVVncxpTq8emlqOZ2Nl/STXb/1
# DATA uCClpUec6o9lYUtZHlZTzJrIrMN0NeHr89AJP7lVim2yXLc43N+4so+LCiC/E9jvbO+MNpWFGJ7q6sF0a7pisDlKqdS+i2v9Wxfh
# DATA tU2ib1PQl2UPxjX5KqZdZbmuaY+s1irPywqw9bqyIR/wZStJ7ZbFFZewuquNvpDM/l/POayLNPwWx3ig/kt70Oq4/t/moDdo/c7/
# DATA +z35f7+UqKrOBxTOIRd5sdNVbH9UWMBCZwZ3n783V7flXvdv3X8FdtgrMLnfrvEGW75fqddi15/gg86ktspZLvY67ObLUFiJ0Xzv
# DATA Gmm69x9kpsSkq9XsDfnelsATJ8F0FAU7zhEFy9qrYY2MfISWIVKKIPXnHjni5yUVMlTIm0NVy+AS+FEGto9SfuTyZpqPiZJZ6eyW
# DATA lk8NnqjCLHwZSFHRn8Dilr6n+eMmOynWd2Fls8rVmpxkyBUB6ASB81goj5/DHO9TJ9//l/e/5NreqpD338Gff/nwlx/+/P0/CmVu
# DATA vv/1+7/FK+zf/wMWAteVPAT+zDrol7uCWi7/tM/UmWdyPvURZebvHpwB1RqXGVDpcSxA/usHZkCJ06SdvgvOK5TWfbHjB0SkARIo
# DATA kwbPiT+bi4QCWQq6gpNvElrNcYFBOTBX9VlCUHKiZxbiiulB8wQdb0gz54wP955yHIV/JmeE4M7xYXLAlmDTp8HpQplkZmdBpwu7
# DATA Jd7okCythvLDg2cB3/9fCq9cz52w/usPf0EkhZXc4ROWf//wF1QT/sN/gsd/T+Xn/xFe+ic+MlhSQF+IxQKRjiGgJQDMTd0pywQU
# DATA TKN+FwknWEzhw92DMP8XLDz/ayTy938LVIOw/JrL4mNZeqAUqzA91rt//48wlb+E73+1Fl4iGYCwbiILBPt5Du6L8owwue5sbAWW
# DATA 3ulR7jbfwSa+2wR7ZPV28x12eNcAzt24/EUll441Vy6M8T1BLKvnnXcMpa77d6EG42EqBSvGhA3o4jxaAnUyyXrIxoRzvvcxWZY2
# DATA N4KFgGX41ft/+vDXJbv4byq1snNXa+5cfyQ6fl+iYRW+mj1/It5MT1+4yQ6Mbzs1ZrR/8/7v4csvP/y5j3/wA5AZzO5envX4Yy8u
# DATA xKYKAN6WVl4B4H+w97bdbWXXmWA+81dcyb1ycVUgREoqVRkqVDVLYlUxlkgNSbmqTCEYEABFuEAAwQVE0TTXcuJk0lnxdJKe+dBr
# DATA ZvVksma+zlqVip04tsv+C9JfmF8yZ7+cc/Z5uReXlKrc0x13ukTce+55P3vvs1+erW2BhZXgn9oSdulRqyP1Nwmeta9xoJQdgh6r
# DATA sf/05W/U//uywlojKcbkLki/sW/kkql5jb1RgqsnnoeItfScaPrBdWu/UAfgJrPP/GZ/cjoGin4Tj8TN4DDg5zQzh7PJqboSdfQn
# DATA ncVsxOSUuvCWOSXiK5JOqJyefSAwOM9FAdnVCDFyxJ8zIf7Jy39Wf//dy68TNcO/wPQjP8csILATf/Pyl8nHw/kni0M/gLtYTynG
# DATA QDGuiMiVSQQHLHJArxHBQYOp3bhx+0rnhTcDDOAnJZuERUAtkOhwFbWmvXko9jkJfYDkZU1f4iuRGVdEfivj1FrCjyKj/HtkiD/n
# DATA RaKcKpwDJVELRWdEnZkEa1X0MKFa3VAK3d0DKXq1fSMqsaZWAWc6gN+cApcPGCR8qwXy0IGWhdo4di05gXDCGxdZQ9tZj/MbN/Cl
# DATA ExXDHTFSCWZgRcHDvNOCiBcPI/uuChPrTeHQNfXOix5JaAK3ZNPdoBrYAi1anB2qRv8wBeSNMULTOOVWVC+1+FRuQTehi+IbZwSE
# DATA wkCT57xoc35Q89kkZ3KB0kBaurf+NhRhFH2VZ8ahFSSbqeIgxcF+pJQ/PxXYZDiqJe4AjtTJY3Lkzkq1gN4tqCaUSiOj/k/Y6z9V
# DATA A/kbEB+UfBeKnurRV4qs/BT50C+9KQHxVX316i/FUYSHztUI6Y2BXRwenXU4TpaBxuSeGUau1mJUVVBM9j7ZWFWFYnRPCN5fqZUk
# DATA 0q6IfFoUuEwdTGdNJT++4TB7tF6gz8XipHZCse4mM6so924RLyjexS+/ig5ejRvW6j+gXPGbBDJtAclUD3778l+F3AA0KnfsnBUD
# DATA +lk0d3QqNREZH7JKcDQf5p3uYT4ZLebsjJ42GugehW8B6DIviOXXPLRmIAQwLEDgBGhQgeoCmLrQoBCpdoeaLxY/f4fb/2dJdGJ/
# DATA kUbHpUeQV2oaeNtXwMQg/5g6Sn8FGdDoOF2qcWwRdNZejDvY58iJIgZNkBqdhJenlcUZ/fVkFu7y4GMN2xD1QyieeUU0nIqWCLe6
# DATA rGNOrnFHw3OnS4d6oBxAGH13MVXogEkOXc/a7UscPiQwRk4BavhzYA4v/wkOmqCghuZ+DTcaPJZahCm80BCDQ+pYhDMhBmbTaQdr
# DATA KiuKrmtBPVdfXr7P/Lka9T8Rg331P6m/f7lkpS2kk+iyRNHQTpXiVuCpX3WImFRzCq6i72rL1/g/w7LCnUwt65+TZoYO7RW4DY5N
# DATA ylBC72lDlIk5uuyTbco1/hfsvZKHfie5P1IS27BnjaCgwc7RhY7aYiZ7zzpD9J1SRqZn9TCJuqPR5JR0gP7E1fVUmtt+2/iksuvq
# DATA evvCseXrvtsTaR7hhkNvBb4ocMsV3JkwK+M/4Wn7FzhdRUdPC2rgCdFyWl4J1uXcF6HJnWLDET6VlDDJzbudnCV0PDT6qT5DF/Fl
# DATA zbvPB/0aKffdFb1+/fp96BGujTrni+4IKX2f7ynsJT/Wto35cRc0FhzdRo6LlrqC8cTlCQZ8inO9WjyiUBbA46+dFIqhXvQwGKXo
# DATA xyVYL1aqCF7/m1Rh3Kdg2t9qSWikUqlDo3ThD/TzsAInEfB3X1PJYPORylP3z5gLFTSS6shVUFAVCSyXAYgqZEWF/iFgJhIrDrYC
# DATA V4oJ67GnxYobJTBPfuJ4t0WL+52y1JRwrDRtzYPmLVQS1NLD0eSQEiHQ1afAA4YYZEXYKW8mLss4W8sYpyurBOBYXOlKXMCETavF
# DATA OMMa+MGlRbXfi5jmCyx0f/eHwMzA2i1NjDy5NZcOolgOucxRXCKgXEI4+XYzeJPvjRNFqzWPeFJQgUlaRUJsc/zwUuSzbzK8dt59
# DATA Vu4zZAyi1eqzOvb095GL3FW3lZXUfnDVhoWqzqqFtW/oVdOg64Bf+p60zZFNIjTOtEiu/wFVQabtqF+yVvOKJSP8PwgdNs+CfOzc
# DATA KzgqplPNODiKn0I9UKrHk7GTQ59AJGK1fkl1fo52/i23g3bIddvTynJ/4rR6MjJvMbdPf2b06Q2Zi6dGxA9hdxmKFPBev26iAYU1
# DATA syhOTpLDceNwAagtBdXng8J69E3NnxlzhdUTE1Qdy2evIWzqEtCQvEMLAEWYvWKbeKLCntJGAVQk/D5b4r1LzGjvLFc3ms0X6n63
# DATA fkWfQyeb0e/D/w/Cv9f8/G9rd27f+Tf/v2/J/29/1h3ndCjVhZZyYClGBvE/Occ4gDZhMFM3WBvsregUSM6TxZzKIq6IKgI+491R
# DATA Xj31W28yPXv9pG7DZ6rz5te8O68eSa5Tvc1GIHIT8oz7DNyYwTKL/eFnOKLElkM1Sx3+WozxbzeFHBxkyssyVoxyDoFVcNjxFt1B
# DATA XZqStSwaDMPGKFKth0op28SovGxnQHrwDzO2EU9gPHdbYqb/RNEAHauguDesjpIle6C8Sh4Z8kAyr6WDVieykfSH3WfjiRKse6Tz
# DATA ULIzws7MJ0l+PDk1GwWJHG4UlGYX3BMKIMMdw7Zv9TFZnvBVPZlMaXc6MYkM4IhTSDm+5F1GJ8Fx1Q/0Tcu6fzYo05B5WYoy589G
# DATA Fa0CeIv8KXuP/CsY8txUJ3pklA1hafKesAf/t7os/Cto2IKG0AQIbiquW1s0rY9OJ6ThjmzMstsfM01wxBBRshPoMW69Xq9L7WPW
# DATA PgpuFaTP/tp3u1DXsZe/c50roM8GKlbdwOadLgJYSK9hPhAmL5/cZDZ5Xwc2Z826D9cTG9vAOMdigsg1Q32MkObdeWOvs/Vo58Fm
# DATA jZCO5x14Z31moeAfJmsTxRaLoenBqY2/VqQFbt4TvNsO1K8qO+Z/w1vql2oe1ZWU7p2/Qh+b34IO6XdgX4ZlUdfQX6uZDe7kv3n1
# DATA U7K/w+37X8gPEQ32v371H1MXCLLDc81XVZ5tx8kihUdp0+5HgAOlWJBmQvDPKepV+WfyY5ie9XVM0Phc3bVArcuzoR7gFZPgJvRT
# DATA 9dtPAhLvV9PqUtWE5j11BIbcKZTrxnOIB/cAshegUxGusgP1BLW9NS4fh8LmrAKwR44moFbXRCdnEhfIj9iQq0Dk/bT3cPt77n4y
# DATA ulNTZHfz47CIeftga7fk7d7Ofa/+Qo1rdQIJ2w6p0pew6X4ltyTZyMWmjDsSlvSPqJd8RKfqnXfIwFF4eC4xsH9Q+52UO/+IQ/pF
# DATA 8urPiaiBS275gNRxQu/vf2b/XT0R8JGidGhvBgXSr8CDVz0il7eaaODumhIgvFZ+mUD+DuPk0Z1OR2cdl9rRPxCXhRd5h53qSwoW
# DATA aRbkDUE5YgI6pElOlgYqf0DnuF2H5zud3Qc72w8/V2cVf6nttXl/f2fXPNje+Wjn4cOdTxlMVV5C+XyoYkd4OmybjpWx5px5cdRR
# DATA E2k6xSSiXU/0E6IObWeHhwRZW7xMRUySREVElOJppi5Lc39JXoLo6vNrdjeAXQEEmH2dgPRScSFDOG61uKJx7UVA72KzClNO2Hz2
# DATA rR2ungBCcMC2yKPfn4+VKK6iqrw3UtKl0zLH8JgrBfsrCs0HCLSdYV+CuAfRBaFeTewmMixSOmBSvQz63AzX7cykjfaGNrpjdOfy
# DATA VpgxNBieWVtab6K+j6wIdS2tk3mirGhGKZVsNIULSm4+CQaZAxx0jccAALQRnxFHoouOghyrnN4yE/Z6pToc65YYyUpQtXoV1K2e
# DATA ycqdxdRnzlOdVpBo/pOikP+IEiC6Duq24XMtMIa7JJPynb1x+GPEebadtDPNdliIpoGpCebQhBBBCdpUi7HGeu2nhgINvAgkMqaY
# DATA n1XkOSWUIZX4mqwRiWJMYEP4NTlQW7MJchV03f8ndDBEX0IUvTGWJBSZ69TDOjjD8l8poDST3IVPDlLQF+zxQ+OWypjLnWN1LdS3
# DATA OBNPC6TC5TrCU5sLq7nPAhkY3+FDdc8G3Au+d9NHaEVr3qQcNPSEgo60Jz1cfNyboqqgAV1E+6OadupiSbv8zULNgrZSw++puiyf
# DATA TmZ981vdJJav3N/aeIo/lcoT19SFjONrWFElDvwZecATg/gJcoTfJLiQShDhuCUQ1V/9JZqc/rX4AmpAxqzKolaDvmOsnl6mOg8P
# DATA 9gL89SeLASC9wp9Hs+6zE5tGxQEXKloKxivSOGmqAHulaKwYDJDsDMbPa6CS5eTdEqDmi8EZPzVVx6LSunPVeYhMm6V/XPugOXgB
# DATA K3KQPJ2338o+gH1gQ21UjRw9A69vtBo3/l0qySikyx6AkrvGtRJKEEhRjUceXYUXBFgHSQJMeQoZTTpN6D7QkJbZirqyo1H3Wd7C
# DATA KkvsCVw//KMzIetEyJhd5a2wAX7lQO2qz01qeHWxBRU4oEQr4QcSdeN/c53j0QBp6zVYjPvSWeVIB+ahAwd+6oBdiKPNMMEIuBJo
# DATA yEXkHDWoo0Hh74oOBV+MCQdMhuGBoYvDHQ+H436KlwPxXoPBQQm4hdLvgiTs3rdoO4CZSzEtqNUExFfPjFLkjW+m2cGttv9krX3l
# DATA sXOEBUQQndNYLprnVNNFczZJfcmRvpvMeGVFCpwqou1R+vLvmYOAE/vPkP+yyPorUAkoQkSC7S8S3YuErnxxL8TtZ8PxCydZEe03
# DATA HJbcxPiCd/F0NnlxRkYcOk0Oq6knX6iFb6W9br9/llrtoaEQtQ/euyaS4zZW25lLIqg6ohK1D4KybKcHjTl0FW9VfGMynJBVlHZO
# DATA x2rfTBCEnT5ccTHdQA5ejC0xGceoCQ+PCYkhIVvStVH3Sv+F4RlQ8/sibZaLDMe7A2aNAnhxTZpeDy2dg0k5yf649jS/gTkcZuiE
# DATA 8DR/K6sd/PE9RXFr97IAAFX49NB4OCUn/qM4Ai4ATR09uoXIkfT37TbRzZgdVF0oUKZbE27XYwkrpKmWTsiI1FTgHQHUB3gGEWpJ
# DATA CHtJXiWUr5EY2XccXFBxwLgvqjNIOtLzlOKpqRJ4xH/rms51TWFOJzdEEFBqjihUUPaEvo+4TY1RSuUJpSqQa5yjNhirchELsOdv
# DATA GT+hBm4aaCBLVv2HF56KBudRoxLCjyzcOzJHZu7oxHmnLpef/gFEI9CRgJzzcxSDfwESL4q6X6Oy5Of05CuQiX+HHjdfKar0N+rp
# DATA b1B0mg0g0mdAFOSevIoj1YKrOAUcoVrUvHn112kxpKJJGguwUPVEKBeD2wYJVsa8YRkIsPGW1YqaI6ke8z0JKjcZssTup7xOQZaq
# DATA UMWPAplh49g9WeWBaquNGMBGHxvkx8OM9g1OC4pNYPNBGjX4q/j8c4TcCeltPfOC0d698847xQ1gOoELuSKq9zo/bH+o45jMejD1
# DATA aMq5jqzaSnxWjLaDRTHd0Pg5gueBlwdeh+o2p4xN57hgT14sQWIEfMjB6Qh/W3YzCoH2TJ0H9JcDTnxg9xraLGyH4F6LH2jdnSes
# DATA MVMhdDycZOJgBB7rSeBafteGPRThh7PJGPU6NKPq9junnPJ5RK4vCNbheYJrivrcTPyBvobCkqBHo9AgamLHV3Jt2JQ98qdfv0iF
# DATA cwwuJUoewbJSX+DWAV2xuaXabqBWtbuKONoAMUPdZw0+thvJPYKF9Am1t1NP+RP58jvJ/vFAcdx8nuhdB6epu5gfT2ZDdeqGzwcc
# DATA PjsenEKn7vGljHJikfV2CrDC88kkzBxzpI2sw3FRF1AfOBs+QxThlnu8cEGELciEp9K61wVd832ZIuMHxoudOFhdbxPsr77KFV0L
# DATA 6fpk7oKqRd3V6H3PcUGK0hlxo7U1natmmrRuFy68pl3+4i1aLKPzNwdO+TaGVkC1+pCCZQt7BQSdUTDNQ4P4S/TDYuimfJAIKlIx
# DATA zB+qXb+KodRWz8ePUQBkwEt+pA6HFxJtK7EnqM5BGuJMQXNHaZ1TxuleaooDHotwHHnSaTComeKBwBiTluPegB3LRKiF6zXHLhE1
# DATA KKrHyl6T6Y3UBpRoyMyhkoVm08mIfRrxmVqAVfTmWLCTrAMvKzWIOrYjgt15wGnutXKtntwQGkMw8Ax76ELBKD/ue3Q/39NkEgu0
# DATA vTaRdIbkV4Yx0FglvW0bxSdiOpoglRIqrgEKtSpeO+RBjD0umNAqwqcCFEO3c6D91g8nk1FNIh7y3zTovTmtgiEcnDZOzzZsFRRq
# DATA kHg3E908ftZEZyQlzwym8EeNtpG0SOsAe2OTdj+g1/4+n3EXmmYwdsA5jzi/ELIGdBKIIQvQ8NMizmrqSnuDt/VHvhjoSTPI+4OT
# DATA BTKAlXMqf8IkYZXbbpydjNKwf7WSCjB5aWP+Ag4DuVLguNHd2y+RBZmTS/x0IuMIfA5gOo3eYACOVqHhSeuEXRNUHZyqOicDxSv1
# DATA A/AJQRlV/gamwr+HY4S6lY/I5VJxitngtDsaMdr4Df52NJlMD7u9L2R9oL/uzAY0i47R1uiurbhDDnw1/camojybYlSqbNuwEjhU
# DATA wHRqlADYKcTXVG0Budaqbpj5P9QFzdcCyYuYuWSZtuAah+pqVQo02C6kCPik0JUM4B/+2rpS2XVx7gboBxDpOqZos58YyxNMNNBn
# DATA LeogsR9NFv2jURfRSdNnPSAEWUXXsJ8TaBfq8AEXyoC9/RZNwP+Y7D/cKxiUWurJrG8MMGzJrGAstYYnvTUrT4n9wswIZFrI54Mu
# DATA 2uPgZtDvjtSXrzcDPyG/IrBc/Cnc0uEa749fO02ZLrnmMujznnr3SEdXmH6a8dec82TG5xymrHQ+sF1EOhIDXz7u/x2t+18SWBSO
# DATA +JP9/cd7AIUDf6zi+H+OljeEOZE2mi89RB29OcD4/3N0svqZiSUqnrwCCD4Ya8Xlrba6oC35im1UX5et7VehHerLV3/hdxvtdEgq
# DATA BT2DnzVDVs3Gph++HiCyQx5TFr07d26zCPBi1j2LNiJpNcni8veSpraoMLf2rm1OAzLbndgq3MhkphDrgEvml9Zrhm3hJ3oYe5sP
# DATA P9rb39x42MEd13m8s7uvpTWuUnaDzlikxVrYaT3v9oHM++G88satz5qW3bzhfKIWfZeLaCnNOaOlHQ2PNLqo+m1XOxZeC8KciCH5
# DATA kEfH2ZRk/+5Oh7gSIH/bHVy3++zCx8HA6tC6dbua+9Dfk7H31V8nG4+36s7JAmAgRgr6MvlMNRk4l1lsIHYuc71EYlsDZqRsT+Ht
# DATA HgZR1URE/bfzF6v0wron/AujOQnnBEMJfy2pK1NCoq97Hg/gAbq7A4b27tqlBmD7rz6s0scolTcx1/lxd0YWmSV+TOzGGPNJQlnN
# DATA uSNF3EigVvKl8cmIyIaOccS+kO6X11d4Udre6q3AgQMLvK/sJc8OoIm2UjoYkxFMRs34cjjuGnb0JNcykqN12qjgD2Z866NTueJF
# DATA kVmnEjEBstInM0yhcZCqsR+stS/Xl6A1OcuwVg9omGFdvJLk0QKEi0tmbjyBmkxXXi+Zk7IBCgmAFsidloPwi7YzGeWdMmLWcjnj
# DATA P1sktLihp9SnqZG8/AcUPf4SvS+/BNv0L7A4hZGTw5j2twEk3a/xU3rOguuX/PBXBlqOpsS7cqmHaAOBl7RMqZ4Fe09rmdlw7yxG
# DATA OHfE9lgIejhF/w9Gnf+ZnBryTUYcOeusT/5BggUAsV9MhWcfPSDnQj5xqw6A8JJc9/Q9JK4fzmp4LV6bvAO+yhTPlMtEEOp2jpoY
# DATA vPVTBAACmGtNI1KxprzhpGrq1BP1X3D/p+3ftHd1V+tCGuVmcn6B6S/hNmV+koKlmRyAcnF6DNDjTfUHaQMQLZYGwt2iH9mFwDYv
# DATA uSC7gkUtfg2L30Zk8iCWYKyw64vE5aKu53q4RMwkI5r1TRi8mDstC8lcx6ksqWJ4FBvDtZZfd0xag2LOxHhB1agsgio+4hVIPUNl
# DATA 2LJQ2bkduAgMJ0FvVBdLelPUIw32D59+iB1rBVWTwLgBHWu5O4H8Go6O1N9gkeErg8sVrsUpO6eWCmUGXKFz03mHLevTlkYT20oX
# DATA Tw2jJLTSripaHSuvhMBC9bTSqiy75aD5sUxneB+KkZXUs2EfMKYV63ajFgEzlRlniODKdQBh2KZOsvYCyuD5WSU/mHKAexrNsusG
# DATA 1cvX8ELLpt1oBkOqnnQEITiaDfLjmoaYML2v+zJavcR66q+VAXAhB+oO0dmWq0/U0x2vEkcHR9J0O/JaYAhiCoHqPbRforchogkP
# DATA x418MOfsP7WU80aR1cOFuULfp4irImVPBQc1vHAutEXBOCO65nEs4ZjH6RuTAhi8WskNNjXNOWKBTAjG7ao9cvN5d3ZzNDy0eO83
# DATA laCQVg9M+r+MVsUIAQTU/jOKO/lHCgY1qDSF7nr7D/eU9PRfpNqGhKVf4J1LymFfaZdj9d//KOEhcY61HeOcfDGb7IgJGifyvSQu
# DATA a8+kOu29wQzSAasyPP/NwqlB9q79MPliIWBUweg2Gv5o0O+Y7XLAm6B8Qcv9VbzBEFvEDSCS+t7UVJc3pDPmYL+steVwI9vporxL
# DATA ke1dNkbAXRN7sy1yLkO0kJgop+JwQs3Q3fNSsJsV7XLzf4BGhJu0UFP8wOA0sRevUVzqHcTzakIe/e+Mdy9cmO3LA6qw7bkFQw3I
# DATA DmRJrkLdbZxw8oqRX//F90XDyMe/QFXv1xCgoa81vyoNEeMjfY880Vx3W44CKJhrJ5XmizN7CpbR7wNDRdvRKg5uEYyYYzE185Z5
# DATA 26mjfd8iM+uoo+JrxOvsOWMWmJXRvC+AzC2nwRSSZmMfpHvcA3eLOxblRzhYm0ZHbPUHA7ASodhTvt9ZxWg+5GazwF+UUHKxl3QW
# DATA LhVpawJ/0Ib2M2evwI0WWABHjMS3l4926Kwc90t6uaoei+PCmWONcKamNHxbbLdlIRoLb2BUIYr1bgSrrMuXRPr9Qf8xbFD8DviA
# DATA V4Ks/GpjuUIolD5Y4jlRT4TUMjy6tABXsGq70v2UgeA8R1WdWuF/Jguap5NAiGpESgg1HV9XYd2/ZOx8F8QuMDhZw1Jk5LEB+2+0
# DATA EICfO/pZKMkeLXYFvb1BtWlHCiFhei+wnuB+4oXUh4EZl/FPwaa9rC2F3Xt9ZxWU4nlL41/2XqIPphScauSs3wBPlCU3FXGhEq5Q
# DATA 4Ltp0C4CJbXQa8SXzTUjuxqPJQ7A0f+9KfsOdGPZRjO1stKjXMNyBQWL62ytE7U6/uBmXZ2seiuRhFn6DojrrfEhUTXmjKMeM/C0
# DATA AvtevfLiuM4oBSvh6VJQZtN9r5tRNCi9LUUj1PSAtj/e2v6ss73xaLPzycbeJ1kYgRHZpg61R6y5SDm3otHgWbd3dqmZ1Aamzrw3
# DATA LQDqCC2nUQ2XeGiEWupQnTt2pclZFiccRFwpzoIRV37kw5fepe4esAnGKGBW8urvTBQqGBqd4kaj/hWKIlKJrjXrfjgG53JEZf4v
# DATA UTj+M+nNULKYjkbS2AAdI2bcXrvMdP5fp3VTMXo/4N2FzOVFAVuxkewaQrTTQaqxbW8d36qqfKvEdhgzZUCIIs/qHomJKEbxYo/b
# DATA dvk1xklOwK69qT5zWIkHdA6PDkzJtpwp2Ht6ushHOAuVUcSAl2ujUMr02Ddx71WKolslVG5k5WLxAKaqi5rLsuBdrF0JLjcH895N
# DATA rPUmVNTo31xbi9TvkG3bRqGn+VCitGFbDsMi3bSNBcw7AGndOVyg9I6QYeu33r33dHwJxVYkzhS9yyiRKmeNIp8rpEDRCFP1gukd
# DATA HbjSPnrXIdZmEV2umUkSMLQ99MQsWxZnsaH86ungkGGODY3febDZ2bivSPzjjf1PlvgyYJuBpTBUvjl7GD7ijtmAoCjndhuDvVDc
# DATA hfhOcWcNysaCNpkmiUDepUJRnQyBlmKl1fXz3AU/YsM0JKNLyY7TD3Ud6B0eFzzJWC9uQ1THgWPjB9LimMudaK7z9KPdne39zub2
# DATA g86DnUcbW9ugbJS+EWLkjze2Nx/aYvqNVX+A9R6uuQ4uh3roTSIFdwG4hiKOS/wf2plDW6EF79KmBx26CrA/gU9SsJfXWlUdE9w5
# DATA O0j3nnzYefzkw4db9/VU6IYwoDYEnQhlyqKwtYMxxTeYeTlwjV6o6h8j2UPVz2n3+WA1AvltIt9WhKAa7NXIxhEeH9F9wwW11VFe
# DATA R1qEoyfvMC3pqOa5L7aM41ox6SlY6MCfrx2K5v7dW3d8OplGHALrSFGWOqyBdrdIBozIjllJ/133Ssn+C70rbW6JUi/C6Gjd5vzh
# DATA mp6FGitHpVWot7q0okU3ODkdD/pOg7EAJak1c7+ox49JVndsqe1MHIQl6FtXJmExAtReuQKV+jbJxHmEmjVLaNmFu9S8zQIS+kjj
# DATA /xYufLw0hLkWUB9cO3KwsXlcBDJYc+X121i+UN8EZ3OJlWm/qJMcxMSuRu0D9GjCXxluJfo+FmvFpVYCVbUm5xQwqnuAcb8cYCwg
# DATA 0x4YD0nBLLzME8RCRbwx18nbhzyb+h3Bk4znYdEJJcHKfEH1kF9bK5FuSmSsNcpOKgMdxLCbcrGtu5hPUj/Y9/W9YWS9hWFEMs0o
# DATA D8sWND5hXigRVqzHViWkCHlYoXs6N9zSPb5yfEYQffSVm8z9F/eKbk4aCsNTFKXWnU/vVpSjW/hfceNpOUZ+xQg4kI7+QekbvFVa
# DATA vu9KCH80mM2HR0BTeZO3ag69k4chW7JtDXkobWZP7Ku8ldYZuqSQylpCkll/QedUFbpmy2oeI06hdhoJe6h24X1dZStoBKMV0cTQ
# DATA 4o56ntrYdPkYpHYcqVvRpCA19CcmRqozr0LdR3Lhu3GDP/XIFs6EdBqXwca19GgxGvWOwQloOjiBMzWdDZ8rAoc/s8Ko2IjHifrL
# DATA iZqs7FvuO7+Tw2unCNAzhpxJn4RgkqYiBnExv8uwXExJ8jfrWqtTgTjA5dD8hUCE8zNuu5BfZwSwgGGHnpKeIHw6Zkju1ZmzG5R8
# DATA ckUZYVlFVxMXimYvdhMuEgTkMrYtHBf3sjyA2X7pX5grjPVaq0L/Iy6t1KqN4aAHrimUW/UQQCPgU1+g/sTzzBRN6B/ZSjx7XVzm
# DATA popdqVv36Wpid0UrWFw4X74YpaL7d5KHiAdH6TwWOUCtQKZR4hN5Ml0cqhElT3YfJoQZT5lkGdaNMHrVDM8Ged6oppWicP1nAxBA
# DATA R5ShdMwkgDcveeQXYtbwZ0sgkwshC4vM7lytl+Fp3J8q3iLpo9wRui70+tHm9M1H2xufbnwfFKmgH1NTR/FDMb0TLotuJHNQYRVl
# DATA qDiioq3OI0IgXfP3pR2v+cty3+uwUNvzVqh0pCLVwKU0NqVNF+1Xz6FPUb1eIN+gbXZJxOsY3LVheabSAuTrKIE1H2UFrv0+Lbcf
# DATA tEN+7dWGjARc0w1oG+N72I59B/JKIq6NxeFBo7k64cOZRUtioZjg917MGeZSce4zpgMWkMnUA14oFOYD3iHm8arJAuNAjgzH/cEL
# DATA QhzJYvOsh3o6UzTBwvF4DuYybTjZyTzMIQmgJbGHlsLtUEJChkhw+mIGmeJVhJHY4W8H/SNWzGBWU3pDzhc1yHl/6Ol3kDcqrCrz
# DATA TjlWDA/Tq0nRhkYpB1M1nKsztzVHIVZ+l/mAaHH0Ht/pSgfgGegpEvnjnjsoyWr9jdDRZS5qJns5oeCNE8IZcMJ00fE+mgGwRtL3
# DATA 3iKLBk013ML5bTuWZzmPkWXecAHeE8R9TQ0SU2+wqg7pbCBBm/qDaW5+HC6Goz5jXanrBapVwFuvBMj0Ru0gXe1zkgSeJopQoSrR
# DATA NRx1oDcoIbSbS8aboIDbFs1WVHojJt7tn5WBLDFe5YDjoXRAW43sAsWwM5z18wCymg1eDHqLefdwhFhZW2k0sRm4wxMmGO4s01Jj
# DATA qnYerAy0T5ONlonVKWnDkUCBJcI4XhaYISizJJk6uZLVmUEVCPOM2LRwDTWhmA6yTql2GY8HKMtkMW/dXltjFTWlghQf7pk/N92c
# DATA j5dx0ZVOmuSiKyFwkpe/IvePVR3z/+qnUR9wC6DzSw1WSnmZ2Lv8n1GRA37ov1ZHHfPC4XWRKZ+SJ4EwykRIHJ9ZnNiAqB5FT7bp
# DATA Hg6HbjSglYQ6B/1VqJZu5BxcmUVzy3B9fEcRgXQbIN64n0X2ayT+TiZtUQcTVrVtu+3F6mGzNlIvNZFlWWUeXtHAIvmygL7ieFMM
# DATA dXt9Ln01zjs7oROouKCkk6lrspFEa9THfNI4Dp+RfUgjonh9J3cPf3fTIApiTuK8QevFY4nlwJNMXzNrroIrzRzlkADfdFEmg/uM
# DATA CfyyXgdUQQSal4fB2Kk2MU7MB4PqbSzG6PB+MszhVteZfNFaBhXvyjZUTV0A8DLmrtcJi8Vb1/07oXxHRLYjKaHEqZOe95lNEmW7
# DATA ulRAcqO7LXFoueQgIr2R0wVJa8yV1C7soA65OlUKWsURA7dc0qQIH3VOmg52KOC+3B45aGeVHY2jMooj7iEaE55CtwmZ24sHIDSy
# DATA jBn3xeBMZky6JCG3aXhEOLyZxyqgbwyxoK0GOgrxX9DbE1jWf3AsB9/8abV6hgDBmg+oRMp2Aa25QLmmVTdwreWThapBYkHuTicn
# DATA GCJb/GxZVrBGAq6oL79CNAjtGqrddiFrown7cKw2Vz4wjkB1GdriepphF9gYiOpKMnF5hNTPVM72jwbokzvT7lCzyMA4hGzOPqwT
# DATA KjMVdlBmlxk4PHUUiYM2IW5B7u/iZbfJvlkgo9TDfkQnB/6PkwPfYKLkGk870SDnolrWjig9yB1hzgrwcz3lTW8F6omcA47NRQ4v
# DATA HmcNEQipvlBzKktCSh1Z4iK46FQ/7Np1l1QLBkg7MsvOZhWNGLVElCnqXqFMVTdSnk3k6TCErOBWpgHhr+n7fpwAhGJTVPxjsUgL
# DATA f9i1CNQ11RSgrWRLpsbKX2R3lHJX3fU/uGxVr1eHkUbdegKlkht25Yibbc6aIMXB4qZ9ihYrSdV7cmYw4pJB0CuQg+n/K76KXsfq
# DATA FjsaKMLrMavY4LRSSNtIHRnexQBuuow+2t3Mxw2+iOK4s3LWHNGQzDSL0NdZBRsDGyvEzqeADfGhgzrmfma8A4rh2Kkmf6RGH+dN
# DATA rF8uWi0lT6foK9HPAoNq0dyYWtCxg39cYarcT19vsnRdb2y6lp+zMnG7CLe9orI0Il+YIMqWdgFvRm/LjPkOQdt4A9Z3Ykc7iLmo
# DATA 0MaB6mmsTv6h865Saau+xlgMLHXTBl9imW6/O50zyr4XllmYSqyKtqEwr7mjqzXJzTk9Jf6oCfYkcXGM7MTSVWiD8cSUIqjPYg7O
# DATA Nw/y1+X4iKLuZG9qGUm74eo6oNg8dZIXRS7AwXYLtVhptgzCSuu5Ao/p6lyrql7MSEPV1WIIURVoxVyBzgiqPreIinQxaU1EVFRU
# DATA ugU1dUbds8kCI7cdISRkkxVpScAqC6WS6F0KlnSl2jLyjeJD9f0m/qm4iLhtOypa9xJuMikbNlQplfJrQoyzQe28EK3PHtNmNKuH
# DATA tyCxhAYepp/B/AtgQbNKzlpvBnETVZpezxS5e6TvU1VcXsmLs84whY+6U3l9WpY0IdNZdp8PZsOjM4yPZ1LUrKLK4puuWba2520a
# DATA U3U5KuBmuKW7SkZGem07I5lAVqL0t9z5muHOGs8n2hUnkaNXp85VHR8jLanIIOwEVLmMTT2opTe70+FNyI50k3J3pORlAG3Qvrip
# DATA EUGngHVGEQOj4WFjNvgTJSLPG2hG7NDbmvcOWfYnasZH6t25zgTUH3T7nMIKp/ZkoiZiMh72aqDrX79FGIunx5C6KSjwnvlcqMt8
# DATA 3QlY47jDDfiH/N+0xevtDFQZitWpmcsj92y2KcdWxpU7jedIwT1BrFrgxqEmOP7R4aR/5qbr0T1FJV5tfe3WneRGgv+o2SpOEOUl
# DATA V4N6BTJW5K1O+UqtweEtK31gS/KuHeYPJ+r4bIDrFhi06ogOUpJQitRGVsOEikLQ76FF70uTPJrcsgnl5+tXP335a0Jv+QqTQb/8
# DATA HUbe/wKUiJE7ibcGzIN4n6JCqgH2xzINF6UUI1gwJbXPBmGydXRaU4xRlUogdXaaJ0+ebD1o+KJjjdK7oCcbZNrF9nscVHVn7U5W
# DATA Rhaqb774oGs7ezjMupjyujsVahj42JfmurkNEsIjmY8Gg2ntFjPKuNaXk0IQKsJvPWAewu/Rel5ezZ+8/Gf199+9/JpNwJBpgbD6
# DATA wizfMeiFX5vUlTpbH5lrX8Pse03IOctNA/+rxR36xau/AgAJP7kmjC5mrw85XbHcZazQ35rgNcynAI6FbgQ2sT36JCj6SgoBCt4A
# DATA LXnqac3xswaZ0vBPR12NT0ChaoOtIhXrXqaRjpvqy6sw0+YYqmiDVKwCbFarxMyFud4a8kQ1NHOIm22So85y5KCqFP7d2Jg9W8D2
# DATA eYxvakK+bXU6/Umv08nElw3wuezyJ7XU9CwFx44JeNS0DrRRy9i0dF476bWgXRbEaNSv4fhoYmBhYw2qWybF8QNsXesxbjLg9EqM
# DATA 60vLaPxbK6k43UV5hS+lfiwXOy2XVqsksFUjddp6q0YllVcOt8XVE+qZrbsop0yFutDrJ7tXVIYTsnAxrE1HAHfI9JejL7H5+GQx
# DATA X6ib7FlHHfHRIh8+H3SezSaLaS3+cbxTupQaTreHmy8lLcBcrSnA7ipRrpU6GVDSivWDT1hpE0fgdFXaBo8W7v6MN5LXwkRiy6fe
# DATA 9ZiKDrW0EjUUrXYo+9qN24ENvDrEC5FN7wD0IfWsUGxiypz4mlg3QIy3ATzsp8Zl8R8ondcyh0aPJy6We80jbcDkNOEACYSIdGlG
# DATA NG5yQIzPmR43xxlCgkZynHF7iaAMCTVSwl50JyWm2RB8uznPHX5Ct3p3DPybFoF/8GWff9mIR35gUN7kb3IcxN8ye1KY9A6EOH/u
# DATA /Qx4tloLDRTJh2eLuUhBxayKAjQ1+ZckX7ICQf5lDkLSph71xvORI4I47ggev6RrHRHuCbC4SU4XL9QWonMkpWCvpUrigrNdhyI7
# DATA nfu7mxv7yY/px+6DT3f139s7H+08fLjzaZ1SX9tm6G6XN4762IBtVY3oNMWrHbTgCrA4msYRvKjBf+r85OHO/e91Nj9zrw2utBMJ
# DATA lKY9hze0/uJEyWtSMbVsC2oVUz0ZjHOIUejmveGwxZ7GYAkdz1u3MhAg1MJ20Km008Hd3+nA7u10UuuhnQ+fjRcnuODwZ3fU2Nv6
# DATA eH9z91E9sb8/efJYehfSc/qnRhXUk1H35LDfTW50mgk5vQ7nNX25dARVkmikXFmT1wlzx/je4IyuEpFbFYnPe2eKi55svhjOhauA
# DATA B+g8oMoMus99Du3Afc4teWJ4pgNKX/6DvWqYy6S5dwTeOlG30yWupggvKiHPBDTT7wCMSVGzP/i3//0e/3fSnf3oUNGg6dk318aa
# DATA +t/dO3fwX/U/79/bt++8c1c/4+fvvHP37h8ka9/GBCzAKV81+d/p+n/n2s1FPrt5OBzfHIyfJ9MzxeHHt1euX7++O+j2Fe3A7ZHm
# DATA CCaIaDoYMoFanDyZHytp+tlxLExRlW+oWlaYX+o7nf4N5lGgWED9+nP99NlgjroU/gl4bKPhof4JHEX/PclX0GcKLuWqiGbLcOvS
# DATA RWamMUWx9Z/Qpv5bqna8Z05fXa2teboY9qkPTHx1H1DJoDjGpNtXTKo3UgNKjFsAaUKMmsFcfdWgWSej5BeIvla8hxMQqyamEI0x
# DATA 7KsXLRFrQx5UKExwIJ8NCVmRXsq+opyeygxdwNPyeX84bgzz7nx+Vgv9PN0RpI/IlzkRIYSq2tkQAkFIyp+MMTF6lzLYnOjvm4kr
# DATA o3OXeOkb/G+Nho38jkZOXGs4ni7m+qWZ3u2JNiv7KnZQsul3rGnnoVHEF73pcPEa3F3x1q4koCmYvkC8PcmfqelXx0Ft+XoyHpyq
# DATA NpbODzRs6ld//BARb+/BwcHjckQBfajrhCBKO5iN6dD2sNMZjofzTod7Ror6yRdqI6QONpI1PJDqxES0Ql+dGIVG3jtW0oD28z0n
# DATA C4iBKrkwKlYbAgt22AacePsL1ugUvIPwl5q82Rn9eTTrPoPNEHV89eboiXrWtXOAsutkMRdnQM23qVvXnMbH02ppIBk0Ydnem4Gu
# DATA 33qnsab+3zoMdgSx1lAGfjSb6+lFlR7vDk4mc6Z1udbuUIQOLW03wYqTvb1PkvliDCODwwAlUhnENzpq4FriX7igtIKNmZL1hlNM
# DATA HcIr7X7F+xA9OD9b/WgyO+3O+oP+6uPZBJxmE7uc8q36C97ZGbigubOpCytMECeQunA7VMnwJQ4oiO72/MljZ4BgUHUGRhR2aFcz
# DATA eKJvABxD4YSjISy1mBfwM55iULUIjr7J7ng3bsh5dHKz2sVw9wKXPUg3FqqHs+GPGIsClM0fDtTFeoY0zX5uL33dOUC8+v7iaMQq
# DATA RMzkj2r+gWaXdfgY6SJMC62JuGvh26zBZbP4OO5D/PB4vrrPCTbciXqxenp6CrE/J6umVcpwY1sMZ9Zx21A8ZKAoNGyrGcQl124L
# DATA jCQ4qR9v7rNlfT2r4OmtNkq4w3bF7oH5AQsubh2YwBb8x5DtliHfDuhQaA/D67PY13RNR4ag7aN3lhlINToAg7k45snbt7RxUtgo
# DATA i0yUkA2EK8qS9xP/22WWQ594gQine6NIy0RdamfPBgWOisyWhZ1V9yTmBn8pg6HxgyQJImrpK7MYu8dJ1ujtL69moHF3bn23nry9
# DATA dgv+cxv+c+eCMGx5w76X3Io3Lc16ioboD7LC1Q+wIZYtDG7m5Kg7HA36TeQYiXYAt4PIZPBmZCFqUXtlPdmnzRuzXpZM3u99VtQn
# DATA 4wHqknli7oEJGZxnTlTRXvJ4Z28fdgV6zPpRrdA5dbs7mVKYnDXMCQUKvqknNcSrOFIbfZ45fiX5YgSHuD9v6BsLol96VdehADz7
# DATA kWq9sZj3YmqxwsqG+QQIa3dOlTUYTaOW/gBY71tra821NS9ohupqzH8EVql46KFpjsvqWumbVrTDfL74i26uS9T80g3b58z2l7uq
# DATA Ov0DYWMePx/MlByagw98/ieLbh9kusm8i8rjFgDydIdjskEZ13i4+TksnoAJ8NpJ3hRaHBWALnyXmalZXYxGmK6oNksPNlZ/0F39
# DATA 0drqdzur7fPb9dt3L9Q3Xtx8oXxKIm9/MiBmfTSco/Tet5mfEpoHb2POBupDDJhb0cE3i7xz0p2igEJ3IhBQNu7vb31/Ew0g6ual
# DATA 7k7gQJY+2Nrb+PDh5gOUw4Yn6j6Jjx9uPdrap6eDF1OwK8LTzc8eb+3S08m4c0w5cm0VJmutnTt2ZTLp1Gzvls7I+Ivx5HSs9QKJ
# DATA ronMXdDTOrQDHvKgA7ZNAjfuYAFCOlzL6l4J+Kwzn3WPjoY9XUYu61ryXouagD++u7b2zvp3v3vr7Tvv3Fn77nfX9a0FS2EPIoWW
# DATA jW5rjJ7bCfdC7d0F3GBzs4jgI//sDGWzyMg6sHvnHV2MBpGOJ/Q8zRqL6VTJwhaFT9dnbijbO53dzT1FfdVaPtj4HP75dHPze/Dv
# DATA o53t/U/gj883N3blZaVooXLV2mQGcQbYfGK7Rf5j3RkcOoRxaAc9Ai6ADUkzvhm97ec9U48BX4DPksNBbwIAIKagPAacWod23AHM
# DATA 5IHeku223K32MXbI7G5r7PAb39nufLLz8AHUf5Yn+gzcQ3vkczquwNf6rCE3NzhAux+cWjpiCRR5VxgahZ/jakv0nh8MZhPFQLvj
# DATA PIFQbzywDN8jSUUj2Xxx3F3kGPzR61HCiBP1O6EGEj7gDeeCC5v5/ZbfqDlwajbXg9QMNM+4pyyF0eTjIh4ciAtjCpXEHlCzq3TO
# DATA XGRu3iLX5B7xfA/9JdvVc0uTDpXafXPPglUlR4v5ApdqDNbCPEEHbKtXktfr2Fa11kDodskeepKDxxql8VQCTfIjtbj3lLw8V9d6
# DATA 6uJJ9yxRrY6JF3RHiLOS5FMQ+DXt6D5Dt+QVhxWfW7bVZK95vcWbvAaGtm/ABdbKGXQe6FVKmQgtDeLH2rJzSxG71fVbq7fX92/d
# DATA br79XfV/Pwhga1Lu6UNYzQ8h9Fm1xyTcebenCUfTTCx4zyAL2wL6OO6O9oCvI/wYiKuYGx4c/GrI77MsANZLhUkQfPHNSBQpZCzc
# DATA NMa5SPvc73TnaSCmHei3GwTb7s+d+FZkdx4iTJFtgZ+lMn/kQhDTFoRZ1LhUlqyqNX0+gqhmnLXJD8l3IT/u9ienEPWci2HYai5D
# DATA vqeg2elNRk1xFljkQq0rg4CR9lm4WejvlNSF6SbrOm4eYolrttfkf4E/n6iFA71TTQxFa/rsAB/rJ1hSDtUrnue2qIuUovumWR/P
# DATA Z5Dpy70vaIU3lz7QtZD/J43SEZOh9ki0cLlG2/TNqiG99Dg2W7OdNbcF3VP3NNA1JHNzBkAf30XZRt32qQT8un2rSp8f674afawj
# DATA qkoxlYPS1J8oqs4GnJzbJZ18lGiIcIoCU0GwVPGebU+ScAtLza7MKCmkfgeiqVirbWVZ4RDXUe818cgaiJAr1KkaeVP9ebC63vb3
# DATA Sem1Yf1u/e4duDeo5rIqCyOxA0iNq/V93SQ/BjMR7AjSGXMiutBrmicwXJ4Uq8B9hwHPi8Pw+lY3nM34WmL+Vr6JgW1m3B/0eTTf
# DATA Se6bpUmUUKQ2yxxVlNqDMRk8V2M4PR5Q/SeouUEO3AXcOXDWAgmGL+R4fyRKNByM+ihlOlc2e3BCsuJSDqSmerSWX9ZjDKyIc7UN
# DATA UWTUe+qVQ5L4jZ4XsiLobQb+tyDV6LcIwe/ft3Hy8dJq8OSj7HsDc89dkxzK1CuLBGY7W7eanOGzMbKj81zNLO0EV7WRO9npc/KH
# DATA QZRAc3iiTBwBgS/khgKOZ3sY/aiNREt3ywakafLTgUZr3enQuXprMqmea61uDbVPECwLkTdoZr55eLaq9w7G6Tg0AUQyE0DYPRqA
# DATA YcyaCSR4kTV9yuAMYyV1spVamBcailoWtQc7xGNoHCY+C3CZ1NHSsVc56plRXgT7Dlp2DtqU2aWOc2l59OToKB8INflaPVknLwi3
# DATA Uo3pt3SuPqAaW1pzSD8RJOwPUbgzb6h6l7GhjBsHssJXBNR7kOIvN2+38wI3N34RBsdAQavCQaQpyCxTjari9LPzgUY+Vpc5NETj
# DATA Ct0jbaB+2E0QMDRR9+7hpJ96saXgbs6Ixwfcm3YYZh2qnDKCafTNRMX9frAgY8mARTFqGsNbc4ROhD6YTOJeUO9gDF6utVg/sns0
# DATA F/ruAj+cFQWZAksgLAAuidvnQyUUf+GzQmdCoJuimvdjtRSpU7Q7pR42rZHl/KLea0H34pVuYhV8BwWl9wCMU6zTwPAOB9Wf/ZtW
# DATA qWUNyXHOg2vq08obt0l9uHAoBhbRQImMFWl1yRiwSf6li/l0MS/KcF5kTyZvGNNl1AbAGhyCLVnVczgBbxqojQdpy7YijSu6Nhk9
# DATA 14Y/U5YxYgiZPGeIS3T+12B09cQHkBkeie/loNAFenxWE28VL4D6syoqVTUudYNPwE5wBhcZZwJ0NGXe6B2rDtUEkRVd4+3UAl8J
# DATA Gj896RhvByn5imIORwL7u3C3IWzr+0/29jsbj7c6+zvf29wG4roLiPE9WBewSJB5ODEpurWKuOVU9Whj9wcfbmx3nuxt7kKyXtTg
# DATA sc6021fCk6rBuPSIRMJGjI9X93hjb+/Tnd0Hsjr9CfRJTI5xKuCfhmWAhGZ4BvblJhY1x4LVE/pPeadrmtYu2CqP/BVkAsBD6FBF
# DATA xBfw6p9jQLlVgEUZ15BFiVX6BOBpLHs+SIeepCEvI7ANrfzTamnXc/qigxVawYfqz5argelzKm9vVHheoB4xotRuAxirKyboe7fY
# DATA xNg/ZL2YYdSisNXJUpmzsHBgRVbNprCNkqjeafcMDLV1qdp1rS+RyeGHVt+p3bD1nUzdLeBa5lt9KWzIXV2S8cSDuu6TkP1DvBBT
# DATA mZS/NJSivrToQqbKrDLvFZQAp5Kg/MjS3x8eHQ0Quo9uBPew0YmaM+AlSuL1uDH66zOzPU+5K3gseO5TPfnqof5Txlk1o8O9yIJg
# DATA VHcYbkyq9h2vJ+DAUehGjtXhprJd9g64L1BAOMSgi1nbkmVO524Pte5R21CYRNO0pheFDFqCtVu2TCcipd7DpOEf6glu1EeYI9Pf
# DATA uRdaqQd2pSMWFJrJuRUyLkA67PbP1EN1g8Vg48XBdb0g1ymn2kLDjUBxrduljDg9JZ7Qp0s+A0WdYtvznJun7mcXqewiKm/QK5DJ
# DATA BmXgUVU0jeHfz84LxwXrWkbDHs8GqgfPjufGbi45orqvk/DcSHbR8pHYZXDji/qzs44SevzgjvSBWj313ESIkmGeyGB4dFzMBxP7
# DATA c6YIK4yZnDrT+9K1GI3582N1SKBrH+BOT9QHwObQvnAGCmu/W/dhg46KxwvBhaIzLH2AYp61w6DCbqNSlBdcP6BpxF82AxVCpvC6
# DATA y4saEgOwgVIqMyYT7XvajB0hi8V03aKXltNa61IbQSaNXuoK3a08CapAeKDDailyUA3TMndvxlv7TrJhfZPAvqLk39FEsVvWMSUG
# DATA pIc80NGRGABsxr0hIM8jNH9yqATU/uiM7oCNaENOrP7rT3F8mvW1V3Mvfl3GvIqP8n0eL2mzIQ5+CPt7NoDzNzXnfD6x8xEFeoCt
# DATA bqwgaVvzhHBMlMq2etd11fbMlFYec5lbzrr1bV+xIcVWzLCR7Gh+7UCmxfZeAZPUA+Az3o6yS5aFI+xRcO8Ig2NlKLM4aqqQG+59
# DATA snHr7bt7Tx7toV8LZdPjMIhGftxVL2tTD634ePCiP3wGxxPVPAkyjymlYlW/n45TMgehBIz6eHFzezaaHNbSG0z6s8zloUSR+8zF
# DATA eJqu8xa63gZWJzmjLGSeUzHt1uaUoYdQwHIdfy2WMrruDHXWZP66l4jpRr1Sjk0v1GOwvrPoxXxKSX50TCd9PFRpFJbgSogEYZA1
# DATA ykPgUJv6sAD3IsUF2Yl+U9CKe5Wq1BJpDqo2gFeXVbi6aKAD9Jzj0PPWurqhxxpBKS2ECpC+X1p3aCsTr4u6o8STVQL5i0Wcx3py
# DATA hmaC4uj24AN9E1rlm1DZ1zrePBpqDjttHbXk7h0QHr29tibkBx02bie7maz/vz/5X94GP0C6bxqbYuROZ7IjcYTu0kjZZQGsl7yL
# DATA iChXdB/+o72d7QcIqV54VSGCc7Ubh3lqiAzmcSGpEuVL0NuQl15DmLkEAcDmlTQMaL2qihaHQ6lms+Kg3PX/FmJX/Ww833785zu3
# DATA 795ac+M/19fX76z/W/zn7zf+c+d0nEzGSpieI7pXf5A8W3Rn/QTtFfeSLwaDKUY5wQFTPATBHtAv5cz6QD1XBxKKRyNB8YbHmexE
# DATA CCc/IcAIE5epjuJ4on8Mp5zn8vUjQ49Hgxf2x2I+HJlf866J9bRJn0wc6eBkCqRiZWUfXAwTnVkU9MSEg4izla7s7uzsa009AQCb
# DATA cqsIqWhQU7KVB5sfbTx5uN/Z+XR7c7fDX6Y3J9O5/ShdebK95dWYI1Hq879FDTQ0JFq2cn9ne39352Hn8e4OoEq6tS2OTm/KpJKN
# DATA vl8jLNFsAj3e29rfvGotOQns9x9ubW7vX7kroyGFBD7a+KwDFXQ+/Hx/cw+cIm2gjHkJz5UIjVPY2d/8DOc3TQ+ejIfz9soDIc1Z
# DATA pT9ufdZm4ZquIBhuazyYn05mX4B80GCPoD5kuZjpeV6hXFKtEyXLDNGAzeVWDjilZ3sFeGZLXRghG+XK5otBbw/cDlvmTPJ5TMo2
# DATA zk3slaLdGp54hVwqsZvAqVpK5lk52CJs5/bKp13gdR+eRTqm5kIv6eZHW5/B7BzYmdiGmcBYx/ZTyA89goQz+pFipoewok/HUigm
# DATA 7Ik+TaIpAScob6V66TceP4aWvIbu48rmqd0g3KWj9ODcfnnh9oX2Q7J//3G8IxyPy8XIbGE7ZI18N8KMcBhV5sDnknNELJMcyh4c
# DATA ggbUjKvodafgw9ohmZselqQcptbxvzIhnb6l8A50oluMq6mhkY3htOOUxKx6Q5PRb8UNKYGb9fDFaICAQmsJpgHAF8O8gxum183n
# DATA 7uMFpu3FG5R/W5PglRsJF+txyO/WY6hHzd94MJeuRqljfgWhkNrKTJ5OtbRgzFSV1MEfAjGGnJRHDAKrx42/2euiezIcoWfwcHoX
# DATA gxrTZkpeABbUdThNjRaUqw+sEzW4/dT060y/H1IOYivs6+/V33fffvv221nZHGntOZ4XEFuFvRxqmi1G6K+apn7frNdKzTo5pEq2
# DATA 702TPhY618UvkuHwCNUD10eT63gIpvOnMoKz6Ltzmr2LJIfNlZzjnF1cpob+bDLVBZ1lPlK0h1whhrAdzpGtqhbPV0D1g45ZIM7D
# DATA b7x3gqAOmsHjyUSL+kqKn8zAbW11fU1d/cBwfsZ9u7dybqbvQq1r72RKtQzUZXRVx979cKEeT9V9c4WKPL9bXujiQncOflPfIlOr
# DATA npZOnHoP0yLrO6LI7YLh6relA4ba1P8BSdfHhpI04yzXcCp4LwpzHpCwdHw0p8gjCv7GDwgCcQAPcGk0bXSJiK6pQauKYZeY1qOo
# DATA 2jx1KxIf+udkl2A2tFa0O6bjhinDE1U3VachmbrjnK7pEK1zlPYH6IcS7rCnhPwd6zgSQCIIKajWcMrM3VoPZ7WH/z3C/6bMJkT7
# DATA WfhFSVnO79ZTV/XT4bg/Oa1BADL/bXw1N5Ab9M2oVS/JF7w3mkD4BPpqqlHdH8yUYI4ECaR4iOZPmFklvVk3Px5wqnial9defiwa
# DATA XULKiPsae+Bq+0AQGDVt25Nkcgpek3STGYJTAApFoE9XXJqs/lquyhXrGQIiIADFNSybVPJdd4Y+wn/8NL9hz7/68fQctGI4Cfm8
# DATA r7g1aNUaj5RMv/Vwa3uzMPVpbGpynGxv0lPcGYzeuXTOWOkkdlDMZVXEMT2ZPpt18cgmlDeIJwotXODJoBE6iJagFXue08FIdK6y
# DATA hoTdLdr0NRd/DlKYJOQJKYi/Gayig0QF4XWH5et7ydGo+yzXgtE9RfAkC6J61QIP4Ma38BkLsQzLo/69bSxkZ1l4iImgYCgmnb0l
# DATA i5XC1kjfxejYizR+fKILJRtVs3S1FnmO4M/1t0+oD5rYSFBkFhDZFQyABY2jG7rTl/m2STlmd3C0oOD+hMvrwJR+He/Ok1kXPdj0
# DATA Pbpx8gXcXadgmmhhU+SrhjHBSiBtpQ3ci6sxcGgP8/Cob7EOoW4P6xBaozGT4GzeGqcz00GaCaeECaO2ZSwwNIL6jM6cEzjJKRKB
# DATA M0ia7zxDmirGWWJtCZ0JFZE1ZxNMpg34HjXEeOksy9KNtxq8ML27Vj+331ykQSJtnRljJqp2xDN5K3yLa34rSW+qAwQHRXSUcz/K
# DATA LnLfW1dQD9STG2VDBJ4DYrjodUQQx6BgW8SI4lUkcbrcCjFc9Ry86lBX1Dg9HipOkKpnbgy6elCY5pomI/Co1M9p3wevOfTGK4JO
# DATA l5GvgRDXMvVPZ6HGcA0xwtQFf6B+LSmPMa9/mKxN1m7dKpufJ2Nwtk+efPRpItZR1yuDe6ghnUBVGBoG8y5D3ehC1A2ff8HTxl5n
# DATA a2938+Oa/kr3FUcjHxYM2P8uHONrjJND8OxA0EILF39KIutPAnn6OIOGfhlr0PotL89sUR01Hfzn+h24sUzqm7zXVadEHGKUZ9Pa
# DATA B01FGrIPDtZWv9s+X6+/fcEHus5DykqpPEwKdwuzOyzGJ6xmIWt9HiPWTHroKHqxwcSJqMb6Zeiel+YDeKY6ggTyDtxuMdX52GLq
# DATA rLTwa8jVUeEr9JiwSxGHdbLVisTqVoyo2hYHruJeYI5RJY2B08Gwc6Un9RsYQeEo4j4i3s7gzfmG1lymcmDVtslgTDom5HdX5GNG
# DATA WQ53gZPJ84HDwK7KTRiQuGlJRInOSwsC7P2BAczwKAtt0+CeQe/g1y3t6o9Mdlqo5JoalmpdTaiWysounib6LGQf/+1wSzPQOAcx
# DATA 66kuYB29pmV84L82huq/Q6b2PvC0S7Da+CQtY7XCh0ExPoQ+cmJ6n/rGjPvUzFPPhsBPHQPCY1wKtgPVgGF2V482Vj9qNG+238q0
# DATA CaFmOanirXX7K/sg81mrvyrYy6VzFE5OKev1d5KmDtjYwXrbQ5UC+kSChf3oWotpC1zwiYKcdKeEmEXV3Grr2Oo6+JDhF97prz6a
# DATA w8FoAsEL84nqyGR+jMEPqKWRAReK5sZsRkxrLcCkuvebMIwI+XUYx43aQYSxtcXM6PSXktmBsTm1GAvpfIK8cHyWGlak/psJzEs0
# DATA 0smDu5T54jCYF/Eo3KTRS7i7x2k5OFaHfn1jjNeM2xmH2Vlx4ZDGF0gny6SrsPqCqVoqfbiR9GhQldd5cy7Q8SE4Jc2VS/fIm2Ow
# DATA b6qZu7gsUWKjgrFmwv28zi6kcGDV7Z4lmSwTd/ds5ZILaTdjpfRZert74lZkllkCGw2648W0M8V8v4Tnqd1VXfWGeqfdBZwMZRTC
# DATA Stqq7mE+GS3U9BIsRKPBtj5SMM3zEqZ9pBkS9wi/asI0z48vBM6KSfiOwCo3ZuCJng8oaxpLDHlGWqJ2SfgWIvm1bG2Nkce8eZ4h
# DATA M+r2ZP4R+NtEHOoD0BSGg0J+/3D7ezVox/D6JQQ6mAIWstQsmH5eSHAUlLFMeKqdGTwdoKSb2cWUPTS9YmEDDM/BiXW6bsQNHSlW
# DATA C1vD2BLZJQo2cSoxc/P9/c+yLN6sX4UjQz3Y2nXnNF4JRcF7FdUCacypCaZLP0AqBSNbl09ZuHKdX7Ls0uuKnFcuTmyF+bjC1Hpn
# DATA FaFt6awSyIDXIefABgc8wgfiyXKwAU6Fs7P98HM/GY79vf0hpK5x6FPJufFhZcty6MwOY4plPrzwDZ5a5Czwn/GklpXL34UrLo5C
# DATA Et35VXdHBDmu2o7wiJ3ApjaSd40C8R0UYw7sh6JZ5ebvy51owIm9HvBC4dWijx7F6rY8P1p918KN8ubqHQ9H/RlvGt5/pZzFsmTJ
# DATA QUJxjLvA8bm6GYuiqPdOjsdnRu2jx7Pi3w5uEvAOTEEPfCN4KyGguZEMYACNK1tREI0zq/tqItXF4MxZ1jyyrmYwmqNizxpuzstg
# DATA EvELOYv0FV+1jyYgI+uLec7MO9LmbGCCavG3s9i6hC8eKEHGx/VFLQVDaBVYAQjp5TIGAMP9rQnAyaLhdgstoLXYhgN3zviG4zPl
# DATA EFN0/rxJaEcDHTy0fvf2u3csOAN8Foj7Pi2Dzk27w1mOWcXzGLixQPRniKS6RsQZYwhjuC0ZLImqqLATBQIKmZRxXBQd7GtfCeIK
# DATA AJYc+LEA4Mogig7cfNDkdTc5hIwbHRx6B7xmWvinc8QlWNIck60iYFKVXSFG4burqUe8KdDZgET/Gvw960DiM7tf0Thvnpc1S4L+
# DATA SA1D7UT2k8uT1VX8mvKOMnDGKSVjAFOes/3wUItONKxkHOxKiyKSOZPsbfIVIV46JgjatBhaji3uYv9QiQQ/g82apnIGtYoCa9Ep
# DATA UNuZwZSad3vHHUYBFSNC9Sys+VXmd5eq49pLZzjcO9wu+lVmcRNMekBYcu0Diym3Vr976yL1u12+7XjY+htv0d/AgpNypYdRylTt
# DATA TfIqSNUf3CrtCRSJIDYOCmOco+paIz9OQ2nO6OwcEkc1OFSNRbUn46GJFgpCvPVScQd0eFa/KXVglKqgMAK9SFciSimWhZ6WVJT0
# DATA W/isBpEPilXlMk5Od4J0UtU7qDtUAz6P1eMxuY2gS/DzoHkL0bQOUi9S47CbHz8ds6NQsjpYPB0jVpNDS2EjUjWgokNEW5BPADB2
# DATA 0EtSs1lNGRgXlQDNQBbJI0pjiU4shGjDraZl6jt4u6mRFp0NgTgxaJGA+AtWHvLntmr1imgZFYL/6kKgyMiHL9iteroY9+YLCtru
# DATA HXdneSu994c/fu/9WpZ6tYGJZT7Ip+AHia2q6qEOrxS0MkDob/S1dW6q4J9Vw2IMWoVDYTuJf+q5G+23Uk7mE70cFvwPP3CW7TuM
# DATA bvnvUItBCD/w+390fletHzo8mYHM1YUsXTCg9yDJCCo19DNTcYbPGcqSn+X+TbNwm3hbhQ+6JXGX22n6GCnZRYI+1wzFUheIUQ4k
# DATA C31x1QM4Nj3yhvRQ4Gw2Yv2ecw+rP1ffbqyvN9a8J7caOgzzQgKZ8YyAkE5aCXpwsNaG6nWXxYv1NoOLK3qRRonQ6QzE4hmiZ/ox
# DATA IehOt5Ui16lpIrw4Ou3ocBBEczFJyc300FMLo8SdacIQuL0MSY5unPHf9PDeS2RJdfO7dUkqQROpo2gTfYQOZLVNvw3TXf5cAwfr
# DATA aYXz1zPJmv0prdIvkBEpfRTG/K7Cbw7z17ML/66CSgDYHM2jIkPzwqLojYtlNZymhjpXC2rmgXvLIxz3By+SVjDHtB2Oh+jGCEXe
# DATA k4vSdFEccTqxGG49GhnpvuDTt8Bo66yp2JSmCG5O/PTAqdFHSKTyLe5i3IpgBq6veU6NWbzCdbPkxVIDrDZx6HJvcY8ne9CRJPU5
# DATA IIK6mTjbNSyX+CiA9SCPQl27GWzG8AsOdB1LMTvohzxzu0X9UM8xgNHkC9cHEVZJ73dcmEDrgQdc32WkaGzCVJrf3C1hrhjGF+q+
# DATA YyuP3QIM2XFKR806QanwAuGD46oF+3hBoRFG6jKNAygscmaRC8BUHMZexuF3IY8C4TU/izYEuMZ8IzK3CD+CMxJaZMKKgnmJXu+v
# DATA 3JXuGMCm1FV8OLfxRbpDKRuZHqMPhs4MIzN7a0cSupo5xQNAbXlDIv8ZxHnV/IS9TN63TiaOameaUfyF50+ivxY+LLB6tsJlJmeR
# DATA 4wXmOXHG4OgwiyO/qCnKkKULaSB700vU7UcKgko3UNAv2cJ6pSwWIXk4RAdRNIZYiihsloRoJkm0lXgpAK1OsVV5hKDde7ZDEwJl
# DATA SleiddZilaalxx+5R4EE625300fGC+GzLA4RdpNO/CXpzu9t3gq3gFxikzoP+QRpKPKeEky0Rmol7GV86lzKhPH+98CozWQDPEvG
# DATA E297eXpYMlvnmusIT2wdkXoyeQ5oG0ZFThA/4gE4evraARlZXgfvIa0hmBJkXsvVBAtmgz2AvgLjzTJHQ+Xie9u+GlXWcF7gY2BS
# DATA BU/QwA29r/FiITcMFWEUjHmobiJ+73QuVHXDrjskx4wOKQZgm+LMtCKusLpoPRmMMW9YxgYF/EHKWbfHAc2hddEimTfjtWXunFlW
# DATA KvDhEpucOuxFzy4+YlubEWvBBr67qbNn9ocCBTQNFY7hMnFgt7eZXIwBsZ2MhDlk9La4c4nD9zhPDKY53+9N6VQgaH7gUWuov+5W
# DATA K3Gj2au5aMQg17zF80dol8+GymdZJSg2b+koDj+2dprKYvnSNdOOCeDn5S+NC0URWRv+7jKL4xCscGl8Zzhf0+xiGNIG7dj+19IC
# DATA P8ICj510qULmKL2EV8/S2sItxW57vLPi3j/hntUDbgWTUGVD+utaC1zm2Ccq5jFX5Nh3xS3suRhG9jDN9s3lW9mYoGi8GtEv99ni
# DATA qDsuZImaZ9YFK6zAT1d0+JqftE9wneCmwA0FTToGSmMth3sPGyVnk+kQ2RyApTRA/4gIYjX8qcEFG32ZcAr8OxTjCWrluqSrctxB
# DATA dzYYdc9WHe/aVfCubQCgbko+VA0XU1I6zybcCePrvcw1CnxItSdssWcWA2n4oBr8Z204tRlQIb41baQoDagfaECdkiQwnAauXDH1
# DATA Z5EPl60NryC6H+BrxlqvO+j6MYU/URNFJUR61gZF4GbLpgVXQY2WbdBHvCznw+lFAwJRV8Ik1w5Jx+L15M7ad+/KIRvB7Sg1ADhP
# DATA xwb05vEkZ+CbHJQtqqFk9agc+Mbtl4M/EaB8+BOmqNpdD+1DOzcCiZ+VhA7XPmhi9PCPGYchC+AdbMiVWvWLJGQAqnobenznzm2O
# DATA OU7Y8JBcn/VWe11VhRquV9uqKn7dodxg2Fa0+Xl3NuziatSWxj2rbcJd5Xm5SNz+lPGso7Q3Z6qDKZHYT4KSpZaORK1U2H3MKNux
# DATA ewlOkb5O83bXL/2buEM+IJotZZgGoE3Z+XodDaw6cbnfpJ2wyOa4QwrTKUrfpcfJ6WGr5S2Hk2JKNuseQn8SHKPUMOpph+dLcmfs
# DATA iFNRGPmcNwDnQDHFA6oEj1AouZb0NMJgwXnspDsDPgoe/UQ/kNsjXzB7rAk7y9dS5cdqknuE4nA4MADH6SWuF0dKXIAmiTeWGVyp
# DATA P2ob6mDe8TAgX8DgfF8bKke8EIHDhBsXzir3BN5nItMofFZwnXRFFEAgS3zhpMigfTwYTR2Dv+MyZO0/uvdcvkjZUaP3rqUxigv4
# DATA dPwNAAMCMYDCwS67Xg6tpzqD1g0aXLSCS4DvObVlsYPDS1UwzRXvwdTZCmscbVN4g7ngSUVC3srKv/fwFKWQOpr0DI4D4xoe9cbz
# DATA ETlAqJcddtnV7cOzNHRtM0VN7p3QedeUYQ/e+7ubG/vaYXf3wae7y5x5wYpyV1tR3KARz/nWtv/79rx13aAv64ILUwaI2XrmpL8m
# DATA rlPjCFdQ+ifTc5ivzuZntvgZONrFISoA9QLslM60xXV8HQpf0aEquetppZ9GLdlXiHMtBvvhaCx9cEQYet7EloYQEGeIjHdFqWup
# DATA KNbj0gjnG/ChlLvUVcOED9GUKYpPwWq1mPmtRTkA7Z2utXYVbzXtK13mpnZls14Z8J3Uswnlq7EurgSv/OvrZVwJL6GRZ6vq9kQ6
# DATA ZoZa+FDMuGdDW74YKmIbeqM6EEmdevnlHW79/hpn4aQVnSff1+1ewpqcg2Bok9DqYIYAO5X61s6ivg74cd2mP6luP/Y3a993spAJ
# DATA DnzPj3LdiHWfj/GnZZunfAOV7JGyiSzdC685icUTWTyZkV4UsX5/VxbMtxt+mtvwppBSV8Ziuxp55p6geqkoCnZcSwnjuDcfIWUe
# DATA 5hqcblUJdKhcXI5+LIQzAYiYplc5qFLvBc7jDdBtfjE4y2uSQ8Y4RmEQbmSYXdX8eFXdqyCNkNu4DSgDH7Zlurq616Fo9h+bHWR2
# DATA gmq0lUhSH4b4L8ioInNVNRC7W9/oa/irsbm9s7m9X0/Mr/3NR4/3PzcPNj/b2tsvS5NTTCrpAHiGWVpARe4potz41hB0nUkEoNNE
# DATA uRSUQRkBB1BHYUsWXjeoIaSjJwZgTz4/CICs6PEl8Wt/D4hXqkm4AAQgG3gtcfCISk0TVDzA2kAp23slhe0lEEQkMtMi+1lEsVbK
# DATA fGqTm3p5T40D9/PhZJF3IvEk0duXhJ1AbW+8lJkc1DRyoI2zWxDJQjZeZMEStjD+0jE0O69WBNCSxXgLuKL7upWgrTrWG89o7U6Z
# DATA 9veKfWgdvyCdkYhWwINR7aNEu2nRN86oQTMXCLeeX5qRHOOtqdfoLJAVIyrrpytaQ5yj6SKGQu3OzWsiqgK7QFtPoHOoJ9EAMaD3
# DATA 7cAeg9W4aBPFWI4VjplAZJlgwOA5RcZjrT7ymYyitKBmYf+0hyzl1LHG1gDnyMeLcDa+r33xa4vDOzlV+LgMkbnHHdfpoDNGxyUF
# DATA gax6zmblpjF3Wv+UZiIBzdwz33R7pV7bY9F0xEqzg5tmF17E0dZQunMOvTtfbAd3Tns7ooz2j35Lnk+CtgvPmecwkUWb9gq1gzMb
# DATA FilYLudcIDXvL06mbFbN/EUmna/R7l5FGAtLki/O68ikBNItIyYiCBuBDOdteyG/BcofVy9izCwI/9vA0M8YDhyfutK8kpXF3XJT
# DATA vsBHkV30r0Ry0vSGYQhmuWEL0b19+4ca/gES0+IBlt5Gli14hNhX3XEFn0oQOyd9HWaqu1IOO3zv5UOjIAsniRvKxTRo3Hc8fiVu
# DATA I4aMVoilTML6q0QQUbEG/u6r7AVP3wFTTesi1sL8QC0lBrwN56IRA7DXLun2KjdaWgQJ5eqUPAfD3HZrSz9e1WQ1niPOVoWifllt
# DATA ipD7HYFsdvHCwzHaWIIPyhoI9IVF0+YEmur8dlQ2luQO09HpyJ6WWdBQS4TCE6Uax8tNUaimAzsH14VmcUa2dJcFRC+TSKRfcifK
# DATA zL1075KB2/ilEC9dOSpAfOJQI3thC4fk98U7BhIFxYl19npiMrVT+HCFxjDKzTmQfE7dAKJwDbEQOaW6fXBCF+i7Uj3tMg3eci3e
# DATA G9HkRfRoens3nOtJwa0kDBbJXtMl0Z07xs/D0MGjwkAKlLSwJWRja6ZCa4SIbxndDv+M6QTLd6xHeS0GU+klOI6I7dsdIbvF0fAF
# DATA REepHq/SogrYpOeTYT9H29hNtJfPFOfPFbmdTXKbz2GWNwpVF9+COkE3e2llx5X7BvMhrK2OwbaqxdWxsHoYSFBREaq+tEUyhF3c
# DATA ChnZSSQ8xB16DwiEBORTA0dSi21gZoBaG3aki1vDFUTG2yukOXSo0bNMKDgPBvk3OEeuJs98Zh4JvZ7TYw8zesnBihPPS+mmfNIK
# DATA M+LTuVLIDqNi8Rmh0LNgBJdDwVjbW0oAm1VosvbZvXKKQllZuRVazBIUlBjtxZjYnkbBdSWvxyPlSpApo+Wtu69TrDGdTK3+qp5Y
# DATA qbLgNklCl+ftnkXwPi97iY7uZRTTvR0sEkQER809UqiLDM9VuKGr8pw3d4oKDSeWpvjb4I0MdjnYZtFcF0ZHRTtSrPjNKthjCuga
# DATA XQ3fNEGrsMHrSUzZW7Z5UUwuun96O0pm6gp4m6miQg5uTrv9e8n/DFvlG8r9vDT/8/rarbtrb3v5n9duvXPn3/I/fxv/85My69/5
# DATA /HL5mXugdcij2ZqPuzkkYjY/5yejS+ZtriePF7PBY0D8KUjjPOgp0SGPpm4+M48XSghXB/H+xv7Gw52PO4839j/RYoVV5lvjeWrO
# DATA RkeJGd3R5Bl5e4JTn65DJxu+xZmGZcLhRxvbWx9t7u3bjMTgUoyvwNj9cIOe3qVHGH2pcxTfvRPmM4akMKJ2NJBvbX9svlHv3Rf6
# DATA w7t3Ip0zpR5sPsZpeHdlb1/1qLO98QhdbhsmCRMR4ZU/2nmyu73xMFJgVWQw5MIo+keqIgfS3c37m1uP900BW9Nht/fFYsqV7Dx8
# DATA 0Nnbf/IhWCbT9671J7jJcAO9/x78Nxl1x89a1wfj6++/BykHELUoH8xb1xEUVD3FcLz3OdrkvZv0872pfgJXBOuL/N7N6fvv3cTq
# DATA IZZk68Hm9v7WR1ubuxSo1JucTIfAZRDMTSO5IZDbnXcunv5AbY1PNj+LlD3CLAB371CZ/Z3vbW4Xlrp9i0ptfra/ub23tbO9hzak
# DATA BvQKY4t6eY7//pD+yZ8/w3/nL+b8GGW1tPGCy58ODtVRHR4pBpxeqN3fG3XVPXlPTTZdK+0N0yiMcx3M1gmBI33QyKWAkeVgkazC
# DATA M71JHzx5/HDrPmzEP9rb2e58b/NzxzgSh4Z0YSG57zAThEHbjNoNhVaFECMPz+aBww5Dc0YBZ71AuwoIlB0BQcmCXE1i3bGMDSN/
# DATA MBBPdwe9BQam0DpFfG6Cedza/v7Gw60HOIvqHoeUFb/R04MkzsNP9VA7bLbozMn2AmAbjLKqfq2/i0qN9OlTDFDDFyUde7K9t/HR
# DATA Zmdjb29zH0lwmjlo7pLQywR9IOnHQd3hgkoou9c0vquGGDEw74Az8rYPjQYB9jGoxo3VH2i0RvNnp4EH/btvI2JjdzaPArnBC5iE
# DATA cwoOajTSC4pJnM0FtF4jjX7sdaP2QVOx2h9PZ+MfdxcvfjxejH6s6MXBuurWj0fTOf6RqUJPG40b2QfcK8w3uhWK6UfcCxf8PjMB
# DATA k/ni6Gj4Qm3f0wGkyOHbuyVC2RVWNIKS2+lPUM699L5zlpX33vvJrbdvVzgCD3YebWxtx1KRGWKGNTZmkBd9iuujVosO+7A/7qqf
# DATA +ux3895wqH7zRBWBVl7mhOruyTMqUSE59zkNV0PllCCMqi0hWdPd9Qv9BneJYnXSMlEc5AeTDWUt6dZJXhpplmWXnfgojQaFZoDE
# DATA 7fjBvYEUD3qTw63L1NRQO+14MquwrwkWw27r/7+nfIDpUHfh7lyRTXgBBtU5ib/wbHiopjJH5QAopV/cWVtbwrJxgvY+f/Rwa/t7
# DATA ri9vPCNDefaEJY3JRdnYvq/E651dt9HaJCeXV7hkI0oo2SeKm4x6LpbmmijLIVFltj7d3UKfr4Ih2HlriXkTnr45uuS8/mxiZ7Z3
# DATA 9jvqw837qh+fX7oj6IZw9WQWlXuo6nvycGMXrzuF+Sg6ZJ0hioLBH9h2LG2MpD1WDRscbnO0OV72hjzi7SzItW3PclwD2TnpfjGw
# DATA WUBs0hIECXz7bafb9s/iY4UUzbYakDVsFMcqmrIDjs2h20MaN3SicErRVtShSbEJD+i353c4K3QawokV1jV32KF3kDrmdrXxxHPe
# DATA auqqetM56reoxUBpbAcScX8vyj3CjUQSkJjjE5rUSvpRqkcG0xtlo5bhfe6klLp1lcb32V0hTwBvAD+bS/HBET5IlIu95c2OZjQT
# DATA cGC000LsJXj94db2hiJB8DJmg+yILDDYXCbysSjZbdA9iWCOm7BQKlExK4uG/RbEyz5yYz7t82X5Vny6hvqdh1uPtvbDDCvc26Ic
# DATA K92j+WC2dHSxTCzouW/7PBxP6t4Q5O8TCO/pjAmWvIatmq/ML/rI/DTflAhXOP77n2xsf7z5IEzuUhC37JCYpreJTcJ4xwyvhYFr
# DATA RhhoukGxrlVYGCDjG7r8uK+U0w8iznrzhveR2C0N8o2iGHuw3vSgd3W+FtsGXACxckN3YrHQpVQhSgWxpZjoWhpzrRUtV5SkitKK
# DATA XEaYoiW2nbt0CHRAc5jJkKfEG2R/JRmvRLvZ8uitAvp8OQPi0u0R2v3kEXbnW7yJsFM6ZwHfjHJxXhPQsmmdfC2m3pt2z6AMcCsC
# DATA mRMqfyf2OdDll6cMq3KvJ8rGdT7a2tvb2v44vN073WWot5but69qtJgzT2eU88HF/5kNjoYAGp7qZkHrB78DFocNSaAP+tboWbiA
# DATA mwaCEr/iCwT54afA/5ZwOa0JcObkgfpX5mVQxWfdEaanhjYQB567ZbJHMIIUoMgQZnw3n5P/aY2/53OZDp53R2lWgkVsq2kAkGYd
# DATA q7o/wdeETozxdV6xhptWSnHbNzB04G88Fh5FB7rvt+3l6J3OavAh4R7TZ2+gL7MuuMZAxUb3JRXdcXX13tl43n0R1VIrPqym8fIK
# DATA 60gfI5oxVIx1TzPG2HCOcNWzKQUvFrrIaAAVF6gmSbOPWaLwVAzmLFxdAytN3jsenHS1i3pOyl/cTVDoQL9v+xGb7lvvYFWaKS1C
# DATA TU5zNlcccB/aBSOBogKR21HuwzvU7Tu2yit2KWIwUvXj3Vo14wIRhX30Jls94bke9jGSDgx6FEpgohgQYRKCr3H+A64VtnEAlbVd
# DATA hbM1/kklqy6LxcwvqyGNtafVtV6bYMTyMkbx0wapoQ3UuX4Om/2k+2J4sjgpSvIiM7p4yVx4wrkmY7bTFYIes2amc30NXINq3qze
# DATA vruWtbPsCsRGxqwzfiXOHi1TGXI8gxqYTQCvb+t9SiH2eqNaC/pleogfODH1oz6iFMJ2CzPFOEFShNEUDZMi+5oLValHqB42ekr+
# DATA gqYgSnKsG+XxieFzY3ajpE9frK2hglv3g3cJ//SJd7YEhejyE6TxKM/PSb9/ceF0Rwv2OEph80IDdlZVpqeqO4rw3N/8ZOfhg83d
# DATA DgDKbn627/WEZg7CVmrevLpK4RTTilAvtHmLtiJM6p21O/FXUepxnnYPJ4u5scnjr5uigYvGEJNHDdAlgrdpJU3n7ub/8ERdLh8o
# DATA SfXjzT0rPjqYQznvTg+KArzYADIczaEoL5vgWifRkX2i7yNjz+yK21YrOcmaYOuEm3QjrTQaELfVuj18uAVGxNCQbyhomwhCoaHI
# DATA k/V1DtZzRcKahqppokb+eyX8IbuQXMi7TZCgp85z26rD0KuQmBHaLwNfCJiwpj4CVloXR6SObisax5OqqSd/spjM2Qs4M6QhODQ2
# DATA wH8g8CRL6BLDPUsSq6lUZlJWwV4x1tTlZMN1w2eDoJ4r4s+Lk7IKy7+/ghy3u7kNdEGKcbG9Q8uHflxm3tVcqCWaa/01PQb5j+3T
# DATA vMxSpvK2icHi4Jo04XBlmoj56nvbO59uE2XVkpXbebHf8gNdfdtsPWM6PRv3pCJM6LpaEV1XNR3Ft6b+DjQXqEiCIcUUDlH9dpnS
# DATA RkYMk8geKG0uoc3+dFcO1gmj2fzs/sNvXM3Nqh8IvylQdrPyl4aNFxL/1dFokR+7UFll28W1QHi6ZV8VZdYu0EHzchAt6DtuH7zb
# DATA ayKqgP0+BuNccaMOulq0OMUGULQOwCpxxsd8oHZUVy153qqldSDwzTTT+bay4AbL/VAfnAx7PLWyMwW7AE7fZNadnSVk/ZTOocL9
# DATA Ead9FaCHwcO0Af+5oxjJ8eAFG1poXUxtdX9GIqrgEi1e9aO8ROXIa6fZlehfmPY7Hp0f+5rJhKAY+azXceiAOpT5vFNAGixla8hX
# DATA AQ1g4kttFhhbGXvAlDM7gV9EDQnOhL8506YBiiw1aYqO8ezFVaDqpME90mST5nhVGgWFqAUZ7eFxcUZ7YweZDXrqDilyDMwnc9TP
# DATA UYApANJyCkNuSN0KRXpCft90b1QzCH6fIsnlAhi9lHkbXpd1A6McluTYayqQMWcFqf7CA1PI/+i7b5QDqrez4YCZTo7G+pngbZjx
# DATA XfzycxnxyMKhc73NqE8gvESBubCUVLjRxsAMpxEXdFBk4RK/n4Qe5s1Cj7O4cLe/uxmaRv0zBbkEcNjJTRoJLlB8CGSvolJosVJf
# DATA jianOiw4j0FxyIQI8+HzgWYD+ndnPqkxnirEdam9V8uKJrDc/QgX83W8soosQHGsFTswXFGTtCW1YcV1M+qs+Ht9lPX3LHHhLgBz
# DATA dfzLYqSXCvarAuOiAFz2AiBWiX41S10er7gJLXV8q+V0pbB0f/hskAOl5qiYRn7cvfX23Vpx/d+EY0UUZec1nC1i/7uEA0bB2r5B
# DATA p4xr7vKgD4R+MBxP8Ag6PhHyC/Uzay71mK3i4lB8Dm1iYLfnpZ8RwzUfL+/jIcMESOeSE3XfBWzIu3VbU7bcQZjXB2tsVso4/joT
# DATA ZI9OYzEFH7YaNrz8Izuzq6QzrvAdKbzMBK1/w4tfzZWnoKPfuifPmxx9wH4QWdBynnA4vAfU1Yr+qslA3qiaoFBsuoTTA0vIHsk2
# DATA lzitbmPxKMtk/4y+BpFuXIWN8WKXGKqOb3sMtMQT1x3TpfTdC2MQM1fRhHCvqlfcN9IbcHdj70y/a1e0in4xHJNWlrVaqJhFtZa1
# DATA 2cFrdbcJbXdXs6Pax9h4m9PDO1gRCFTgNxcZ4oHteBVrof9JEPRjtI1YkCeijbPmPooYhqgAK3ft3AdDMLYy54OIzaywDVwNb7yf
# DATA bH4WDhTLVQoMoYiBfav6tFpslo+G48TpcGhkixnYIvZ6rK6081jiUkZN2fMKTovAcAbgxjsdTc4AVy2mgbRv1V3GRM86EjBmWJph
# DATA MGxkA68+X9cJ0FxFktSFUhWBj9Mmkh8vsiSMVvFcgweQYBLrwy1Lf1/WughDTYOAl8eDGeJFsi9JAch4nO18+GTv89BnxLnVS9lW
# DATA oiGVCdURHV1shqQ2YjyPZG7lWPST/HlvNg/e0mMMk1Yyi+v6Ta8eqp3x4UNIh7NeRUMXwGs5V4sqSWTUvIjf2x8Gi1WOBH+ZRbp6
# DATA ppqO6gtCt9dGgyOIghw+O567jDY/yxtAiRWtOXFSXSkGu3iRhhwWjx6Baw0PWQtMMAeN+w8ePuQ8H4t80EG4AwHmc7QYMwqI2VJc
# DATA BUFcqg3Snd9yEHtUJ81XRak8bYd00UZ39gx7BNo47luvg6iV5hc4f3Sm4sGS1wv1vu22AugtEHnfcioJ9aMw93g/hD86Wter39Ka
# DATA wGv8qxNRouoWa04FKBizSh9eUAbQulONWwrf6GK3MEneWmEKd8Zk74vxqVWjRbWGPiwAob0mY8He53smXQHSNPNr5/H2zv7ek8eP
# DATA L0rWkA4GH55aD91dQfOn+Kh5Yk0omH6CHCRBwZLP1eGAmXK01/q93YmauZjynlpYvIlphuO+GZugXtnY39rZJl3LnsjMXfmQRc7I
# DATA 0sNVeHqWnqDoaDb2dx5t3e9oY7Lit50n2xvf39h6CO7k0ifoWzluVY9ccOxo2Ukxg38GR09uGCgmfncKDEfmKHpVymPGTsF8zsJK
# DATA 3dJyr/En6z6kqw1pLTuO4aouPUYG6KmQQaMtC4XK2DFbCVns1fYTmbd45qRRwDuNbE+6pt2iG/46dbS53PvEkAzCUkGsPiFeuoZP
# DATA 48JChEKALkRhFMnUYCvTvbyZpNRansLfRiiF65xDb3R7LVEJ+lLScxD7/cpzNizo0tZ7hN9XDOH+cOP+9548RrDWspB0yt4UCOtx
# DATA FcAEgCPBUqfIHXieofOV+DawREdVA7Puqb5mF9wRnNuBxenx3EbKbv5hLgaRK9tmdTEJGqzzU2+gJC1nA3VnvWOwCzSL9A9cQPVV
# DATA Iv2UaCTegE7BdtCoEOqMIvdt6xIYxShQKfCl3nYUawh3XBFOSTlEhnut5UPsOF0dyIt6qI7QE4JT1g5yLdei2gEuvVw9wAWzrLqG
# DATA gE5sKiUZu7PsKXAuyRTG4G9DWbjgcERLZ5HUJWbDerQAogbk6UZy1z0NySeKLVbJwxOzTOpi8uUqVcMmBH/wVHg2tiGmuaDwyhm4
# DATA 1Qycwy64SD2ZT74YKBFyMurXk/HglKEV68yiJHKHXocYaVuxSRYKuk6B3aJpR8wTLMKiKPcHz2FOxTfuy0q3Uppj1Id9vre/+UjI
# DATA gHp7OE2ozVIT6GXgAoRTJNwavGh6rgaj/dfW3MieopUUapz4ljYBK9GSLg02WmtDRJvJuqajzVJ6Vg+EL0nMmhFKpilxE7dM+Dnt
# DATA /WbyOkfpIvN9hzR/0vuMnGUcHpqenp5SCBtsQkW24jsVCqgXl4tjZobozS/uC/U3HyGWlzidD4gNcrdDqoxRn6dNyVODU/U3HDhn
# DATA CqHM3huYQa9WvSh8tlM63PAA/7iQMVhmNyFv1m68HvLhjeTWshk0X0hru/bXc1ZOwhCSc2cU2IlkoqPheJgfF9EzRw/KNwjhMTs4
# DATA hM3vS1+4c2SWp2dBEcc5EEvEKIPIEVaFogRNR7WPLkVFvk27n0eTOQkb6JXuCKpJVA2RkGJOfknl6npqfP1jtQ60IK3hqXiDM1TS
# DATA uFHtcRV1mvUsEvlMNyKX0cjoRV7kut1/QYLOPI+m1Fm2laiaH6oTMkZfucI9K1WSXDw0/+kXV7YAcgX1guP4+mI3kTOXjjHVYoJV
# DATA F/TJSOKWnLw5mbyC2Q476wmpiMMZWrGoaBaX3cVg2xobX+6CmOQeXqJj0nRFgT6O7OdL+LAK7XpiftAiRET+6GzB4lUQ6LFY4SWC
# DATA FrnyLYKLm1ajcVce4J2lkhI9NdXj1nVe5saxv7uxvbdxf99GK2mI8phB3F5qUCotvD25VweuiFSfVfiGuzFXLiOMRj4VbMeKiJaz
# DATA LOV6gxdTJcpihKTYB0H+dmfRGZCdLp5wbnQlr7kunSrqkWUXkd5ihjqs1mvJUGwneq65E7Tp8L06/7bLn2nDJGSqgvLGnwSzK8Sn
# DATA M7iG6u6b+6Q97zYtzwg3i513fIMz09IdWKr2p3l1RV1K/ymIzkqZIFKmS5K7wxEDLqEi4Lr6Zu6NZGMUrIXESeiBZ8NnGAzmHi33
# DATA 0xXXKB6Oi2rJyjf9JW/79ow9GzhynF5emHVKxMUTEbWDmBsRj1TehuJ9vEI/rdjotlJP/APgi9LxYwL3DW+U/IG3q4vHbrdl5HqN
# DATA XbWNRmRclG8jwqjoqY+6VyiOBqZ6at/U6W7cS3RSUKB6eB5KaFE9emRwzDjvcrstmXixRCUanssMJTIASQKxg9W4Cttm7u98f3P3
# DATA cwgp/+jh1v39NCujW2a4y49XOKxwJcPFIVtnAckyp930CXMt8cdLqWXpgL9N3sgFrhmG4yZxLuZildBnI7xpeSpBHQVmZYnSI8ra
# DATA CFua1Z9ZofAjjXU4v35Lugd8XZMWQn8p+NJ3zncQVhpp9hnbu1a/k6TPBuPBDLek+lCfE0/vYzwVm0ZgM76LS4SRC31LVpfk+bA7
# DATA omhrfVodNxx+WByHZlwy4lFfl4lzNjqHy4Q66w6+oVgvR02jYywuH95F5g/DIBgyAFyuYoFbR8MZBpmMIWUSl4jlBwM7PxYtznLs
# DATA LYr/pUVXlAAbcG0Mmy73vg4cZLzQLWquauhWLHzkNWGwQwDj98km6ESWXCN3W527JKs40ECb5yw4SE9ifoPAKNZvGbJYUlUsJKxa
# DATA jxxDc1HHnLGjUk//CpRxprf1EGgve90RxMKFq8QBlPkYAijbYPY85svrwvlpnYHPVF3b4krBZLCSMgsrFCG6zAzgzSIHu43pHOjY
# DATA SEYFAwLHz4vAPmIcEWvIm2MHPsPhZ4ZzSZbBGVsZn0PcoHysjlY6U0RzcoLxIRhzrsEBxEVNmiBLUT0gehwUjlyVoU2QAC/iCq87
# DATA YdVi5hF5AVDXzI07GhBgUEcq66MADmhzz4DU2TVzHHYcg5s9G1aVE3Ex58uYLV1VdW3DvwPttZqVmOLaCUGn6bZxLlwb/PYlA1Oo
# DATA TKqQhCl6PrGUvMq3ij2jAtsQ4S1Cj4Uo59xEVoS92m+VZJEi938dAPV8wOqfKsYq0yn9nX9ZEZMcpd4VSAYhbAQUw9y9ouFcklyY
# DATA 3rkBMy5NEIXE87YkE6IIP2tf+LEeckNdeQNV20SXUjtG+EDsmhEZRVyFWiw2V+88aesi+5ekLJoieAvK4XOngaLQt4O269JWr/aV
# DATA ifQrER7q/ufmjRP+V9iB0q0Su+fDM0ZxcibjKlNdAhpFyN2TYY/ciId99eHwaDiYoSlH/GQ0Kd392vJNYrE7QTKFJ6K6Vivk45lV
# DATA ZOaDkdbr1yrye4/eEP/nVIwNGmKNR0rwZoZltgTLxK/0G+fmrnsUhda6NLyWBJ90MLZ0OwJjy8b2fzEACcLH9Qns/xEOW+oF4Muw
# DATA vpsQK4nClCDuZ5dFpZx3Z+rOgwHg0O+bSYCXwayMChpI/cIOSHgj/MT0xPd8tRBcd+64A2AID4tbd86jvyFRgBiwUBFeSiv+bNCY
# DATA PRtNDmvpjTTLLuqA/NcadU8O+10s1vQzwNV1LhcaQkxX62OojAesGAvdeUrcpZwI16bZxjbWtall23hgNMc8NjWsoEcGi4A+HXXc
# DATA 8o1xUdQ6O2xJ3wyHlDpuP2aGCnx/qijvor4/jqHC6HGuRXxEqgafS234ZR0dO44FUzwKskBK+YrpYj8VcmSU+yAJTPkmFBXHIp53
# DATA ReJZ0eZzpK/ImKzcpWdKil0aSxHTeIeXNSpYN6rFjm2t8H4WhWYPvy72Q4gUr3yz+nhze3N3QxiUv9HL1VXvH9bOL3pEpTIvsoKL
# DATA irgR2aiGmK7oQaErwzCdS8VXpFWvPuB7VHjTzJxLZVm5uIdUGaSP8SToPN7cfuCi61p7R4GUfBnVTmjaiGxYHF9FrwmuqdI47f6O
# DATA kEI2WJMgVGyTj7kq0rx4niPOeE1hbTIEvq2fgT8ttagH9lrWcKZH/Y63LlFffr44U+PL/XRsxJJswl8k97VcLT1m//rg9dhpb6m8
# DATA aeO1qrIw3jTWEln3+mC8951DX87X6PvXVBu4KgNvGp2rhzdpBY7LWKfD5eyQpVIBoacD1oYaQiXCPnfzjyp5cYauUs/w78bG7NkC
# DATA JvsxvqkJWOlWukUMPDlcjPuKjSeK/HVHCRBZzS5yJIyTxTzBeQPNF2RggD7nDZMIGWoGRPNOlxurpaurEpkNNJetx0aRUPQFSZul
# DATA ZQQSi5qErpoZo2Yt/Y5mb3VGbp/V+sMSELCXHk0YCRNztXHKW4M5usJnvG0qd1CT51WxiTQfRgg2/g7/gS9z3DBZNL04vG5Ax4Pz
# DATA Twc4VAqgswV+xh0P3HbwpZN90zoEqDcx9uKX0WKo/s1K8lLLHA+b4mntvKqx/MlCdSZPxO5EohidyrrZ+2YrQC+8fRrMkyNyuhNQ
# DATA d2arXjgJ/CaqTA3t/Mvn2c5ZtfnyJ4e/79op7CeLsbqbwUzCloGqF7miqgVz4thMonOijSf4wxov5BYom5XpbKiOhIBmpqarYDNn
# DATA AetYW2boiiCHBB04T7EEMxX8Gy79YX+UXAz33BYgEeRzdZ2fBR1aVyTfHFeT3gaUcTali0gQYE5qeyVuZ3WqgLQBcHFFfKJOB1Vd
# DATA nQ6sRqfDfgrQNSXfzmvIc9SE/cHv73/AnXAfaS1lY3r2pttYU/+7e+cO/qv+5/x7a3399p3b7+hn9Hx9/Z133v6DZO3bmIAFoFSo
# DATA 5v/gv8//+Rnjzq+Tmut6c71+HUWW682D8+vD/vXmdRQQ54rOqCN3vX4dc2uoxy//9tVPXv3Fy1+++rOXv3j5q1d/9uqnr37y8svk
# DATA 5S+Tl79Tf/321Z+qZ+rJy6/hr5dfvfyt+lgITlDF/6le/8vLf1SFf1LwVT1R//6FauE3r/5aFXn5a3ilGlVFVZW/gtbU//1KPf31
# DATA q5+pbvxU/fs36kOqURX/7au/Ui9//vKXDdU8qsKuN8+v68wvqhPvXetPEHACU3W8//Tp+D34IxkpSa319On1wVj95/33jgfd/vvv
# DATA nQzmXcyrlA/m8BK1cPge38Dhh8fPh4NTAGBSf2pNHDw+Hfbnx62+kk57g1X8Udc2h9VcCY2D1rqt63g+n64Cn3gOn96nWlb3INva
# DATA cH62+ngyGvbOvAZYmFvNZ73kaZoPRkdP03sJTbn/cH42GnjPhifPnCfolNe8l0wO/z/23nXJkeM6F32VcsgSu0UAAxTu3TPDPbxJ
# DATA 3CYpmkOJ4RD5owAUGqUBUGAV0D3QeCIoybbODjmOdvhEHMVxxNmO/eP8p2Rxm5uSqAj7BbpfwU9y1rdWZlZW4dLonu6eW0okGyhU
# DATA ZeVlZa4vV2Z+30+o+dVPU3J+uLkXpGGZ8mJdAv1LWeBadnW1diwjKOT/nnccpQtGz/OwF8cPPBbZIbR8NMLcZkQOaRSPBym71PmI
# DATA EHZA7tVLJwDgMimBTraHuDpdJ/c28cIgxULIPIZzrXj354vBkp+Nk0E0BcGT4qwlYAhoPgH1JOeaTf3uB4iZAyYNsU/F+1vvrxdR
# DATA OPeO4zFByNu35KbbvDMoCccoRtSXklF2h/h+K0jJXtJbuF5Jj4/wG2NT3Duh5G/RxVcfTsb8VjslbqV0FIbzdemhCSr9NL3gY7yi
# DATA qB+TpgBZ/8otP8EdmCCEyd3bt+RG+sA9Ad0EIoVsIhxMwuP2UMGpU2cZU5KcpwfRzM7Nt+AGcdN9+gGto+zg9q1Aehveaj3fwwQl
# DATA V5xsERHJ5FuF0pgGx4R1oqA8DnpSLe8Bf9Hl6ChQxoc3bEjvB8dhgn7MaVl3pWQ/UZia++7PAnRgT10v3g4TNPd+CHs8iZMH3DZ8
# DATA 6y3Kj6pUFFgg5gCP6vq5rQSlsqqYYVUJT8jIVLv70SigJpwBW5ujc2Ti9Jkw37RCydfu3p7RbaGHZ6l7LL1RcEwf4mNEiaFXOOIO
# DATA AAFK/hmtwXAVlhpXPHqWpt+88Y4QPfW2ObrYMl6g6fCwDnjprktvnd29PYiOs3zL0JAWLaO3mM8LHSbfFK8TWNWv6YU0fwazr6ro
# DATA QipYiIynA+rVufR2abRblFfYudT2mmpXF6TS/bs/SLxZRBlbzKiSaGgZLqhS4niM6vZR3W8E4/6CFz6H45hnEWEgO8k9Hu29QRKc
# DATA YMTBDkLUMLWXMQ5vEIfSlINwDl5EmokQBl6gb1HGscLMFDlMmdSPCepHCKZLrV/E/kx5b8Hg7t4e0pQAljjL9yiyLrsqED2W2QbS
# DATA zRSvKD268a5u+1xWMvk0PHOPR/bvBJPZIXD/cdBfIkPev/+bd6H8S6vpXN/CoIT+pHw5Of3stc7bO29/nrcXs7yEk79iH385F3++
# DATA h3+OHPwV+/ed3PvFvPuNOHexSLv4xqE/Oz2IB/zzfSeN9HEaag96T7tNCQvSG9m7a/9pFxm4JsiKGQ/VUUsqO5kVh2dUE6kq6EcJ
# DATA O18OBBYqgquHIY12wSmH5cZhkLBowIScNlnWuMQOmAoRTcKB11tE4zlKgPExlSJTTn+Y4hFGWzp/ugR4Q+bR+xoPpEVAIHAgno6X
# DATA Fe+ducZwfaiTw+Oj4shtccQ6Wx7XUCAYwMNwmJKziEYpMyxAX09TZkzy7ofhA+8zshVsC9OLFKNwPOOYFzLpBcMhWgmAJBiG86Up
# DATA 4d/EiyTz0apohHRSL1lMDdTsYVtVmFS8t5SkEaoU5VjMgFaAM7UVwsZTxjB0A8QaYoAkGh5S3BOMl/Ooz+iGyhYmc+wVOKIiBNjH
# DATA oTfRIa3+KOw/4NApLxFx+DSXmf/8/P9JVVkRLeb9RWk/nlE6jCetNqt4b6D9PV7fZ24NKtgSJVdp4Qlk9RivCCfUUkOdKEduqa8H
# DATA EY1F47DEOBB6KQDKUrfTLOfUJ+bc2PQM3WFqxOMjCMqwZnffjE+mAvNQkbKHrU8Wg71xhayJncotKUA4ZZV6OUa4fiiGPopTaVrs
# DATA XkwY4j8Iw1nWqYN+H9h/HKMz9Pt8/QgJReBiBMUTVyZ5D6STVrz3Y75vwa1Gt4cJNxnq0vQoJDpDhkehHiTIfN7DaBPNpQiUtN1d
# DATA qMYWZNxs5qq36l4ZPiSwiCKeUGKmKoY8eck15DuUY7MBKgWNCPb9DWSA8XCQhVooifQJ1kGALFa81zH4yB4GNEkCvxjS2KLMld6D
# DATA k2L8m5iUQvuXnubs5mx2muHsCJNvDOxfButfAdTPgybC+9991IsfEnz5KYRyemylZbryGA89IsQTj8flXkhz4ShODtIJJT16jHQf
# DATA TYKErOGgeoiVkqMEoZ+D4yDZK5dnwSxM9g/78ZgekUuEy/YPMX4d1Nqzh7dqlVbTk1+Q1v4h9rPTkH9SPkmC2UGPLPBBmco2eBw8
# DATA kmSiKXWQaH4IFYHyAptUCeuF5Xg4pAIdVHw/nDwODkZI5xHfM4DqCHeSMhl//8GU+u6BP3v4WIykFE1ni3lJ9oGV8AR8zSPOonqX
# DATA vrMifx8NopTc8JJ+5lcPx+HDQ/IWR9Mybx086IcQtz78CfXOaLgsq/6lL9P8lEAL/OpBozF7eDgTcHBANUFjpler1PD3UFrgoDZ7
# DATA 6KU0pRl4Vv2tVDQGj+k8X9NUXn1ZtWYSDKJFqn6WLyXKgbRH+UTy1GpWD2kqlVI6s5hVug8L1XiACYyqk4rpYrp2siuPrGzSMDVN
# DATA ZefVijmopH7MCBW7xtNwcAeL158+WikoF99OQExMJXFALQOvMngUz4I+zQYPKs2mLo2aA5JxDAkgpGXCgxE8kHo0f5GNonBNTKRw
# DATA URtM8d7FhLrFMn/1EXVtWMxBvdCofBfZvvysbZma5rHkg8brvR/zFIndOPXKT/eti2jK+NP9FRvmmfRBrVr9ds7oWmR0G6wLr9/f
# DATA vR9npgvLrbQtw9XGVteFKOS/ZF2U/Kvs+tQ1D1VW+bMYcXl1EKFuV05HCX05qD7OJUdY/dNHOnPVx6ZCrFqodaqUNhlb9NPwgJET
# DATA uanHPD8y/fsoiQaHRzQMVepcslw3qVbl7goXyTyzaTDgZNpIpdj/7VQblOoQ+g7U/o+2tpEuXa3iN3WqUoGUr/CIvPgjO+F2tWoe
# DATA qXqVBj3yeFQrjfzSqF6aqSG8PI9n9PioJqOfvA7zK8BkSagEfWj4u8lsz6808OpSq9I8Pik1K/iyTyN6taFyqupk/3BMSIhMAmFX
# DATA ZEB+pSGBNTxK5Uq13qRHDyfBQ1WGWqs/OlSZ6sXUPydU0Dpn2t8tczUZTkt1yprPFY+s1TrnZI3y4jdRnfl385vr8mZ6iadqnVKs
# DATA FxPMP8k94zEqWBet1e6PHkeTo1J6fGSshjXXDq3+qgwkWMzjxzInLvF+BfHoqqtAmK7mV8mQS5gw7eFJr+y1MKabjIiTslM611aL
# DATA jovD5eT75ydhOGVLrlWaBVOuVZtmWDHVts5yH1c4eiF12Za6bEhd+qt1qWvNr5JBrPVDNJfIF4jHBUYP+I90PF+5Vv77mMMh59ZC
# DATA sZ9uersXiOdSUf07gMCfFqHHgUEqh4Vu+biCaNAj0DTwjcPoYTg4/GmZYzBU7kN0ynINrXwIbQ+qaVT0hiHaDAsoJ6csLugRUsGT
# DATA jysEaWI9OJZFnbCFtsuPevQfs/cNY+9iMk0PasPEo383jW/cQTl9r0LIgV7DZeUhVsOarEkbTeoIcvcwOlokoQGS2dV+wNFQK51K
# DATA x0+y/olSVTr8WjWVON8WOoXna9JHKwrwF6qmWc3Mmu9eb9PqYR6Q8lnYuTPZlUrD98rw17RzyS/yaDDM30VVh5Z7tENbJuGMZoV7
# DATA 9RLZOTXKXrVELUvDRpajx5V+kAweWZ7F8jotdvVFK0wXyRCHxc/BF9vhqLzXmx1g9l/uj6LxYLWYfEsF4fNSZbKgSekjGyDwFUoI
# DATA v9vG05U6PMH2fhsNdNf2qfXwuUmDbIP+rdO/LUCrQjuxfeYagGN2+e6yAagbB4NECqOhlPlgOh9Jnez5031Pl2VTS/irqO1xxcRN
# DATA i7ZOwwAVC4OEucVTaEAq0Dh+uFZ4fXxAiohVWk6u3UHf5que7fzaVVyn8kTzXWyUKlONOHp4yfUSls95XEFswaA9/zrtEm/ixZxV
# DATA iKh9S0Xg2wV6oL+2B3JasqnwUW6wErhnj/OesrktNqBKxv6jsW5GafWFugxHJyM+lonR6oAmZTyK6hwdUFHmS1NG9oQV2f6ew9iV
# DATA pkbNqvv5MqzoWOQapN2wS1c9xF1lXsBRb8nimOPo0Q5wozBHoZGD5k1RP3xkV0lxPqa7o+4e4ncr0ig0vTyyQJTJenUHNyHPegGm
# DATA GzQf3MFIcrbhmW8+vgHTrXYI26fkx2uvuhtAy+fSm1mOWf2UknOfHj0qxA2ogwRHxeiIQNsttmkayJdJZJK3mU5rdVK5oWv2ggK2
# DATA 1T1pxbcWcEFxCBdAoJL0ZFKIRw5q1jyr1uCRUrpCVtHF4M0gSEdhvoJ/PIoGg3D6aa4D/YUIEQbT+WPqbo9MHOwhQ3d7boT5Qfa+
# DATA xjld367KzqaOXQi7BdPlCcLQj7E2Iq08DCbReHnwBkGsmPxy6ZNX3o16eg/9e/E0/uSV0oT+cLr5Pk91OSA/HI1Tq5r83e1RxVIe
# DATA FaJSxaBVAa/rd3q52S13YTWJOq+7Hua9I+fYVxOfLMW67e7Xgc4dAGDR5DtZLq3eZ9lAE/5V3ZALa/BMZbf4JI3YWbS6MBPdYA6V
# DATA WTQel5P45HyUrTD1PJyZVtfDaCP7CYO46f8NNUDPEcLj9Iq94DH/pBuOhshxMEsJlagP9gTatkB2zPNRaT6QaRnXxQFyk/OjOxnj
# DATA fBvWelyhHISPeCSXAfygdqtcY99oxYgs0CCYIV7MZ4s5n2woVpbMqXi3fxnLNmvQLI65BfM4eaTd7josKxatBzpj0I//yyQcRMGe
# DATA BdFaNKztP9oYdLAjDfUWxl4VVcj3FoVJVr0TG4ucxsB0V6rJthmen26cfxY6ZR0zV7sq8/NJE3Rp8ljNc6MLgTENVjfnx375+ilk
# DATA HYsN+RnijtWyAhg2T8v9oY4xNi2Uoh+8a8+lbPP0C/BZw9hVu2jU2S64Dksa5W7MD4dlJPTCXr2bNU5uQuFLmE5NNfPuYffS71xc
# DATA HkTWzH94ICdTMuWe8ZJmWk7CwaIfDsqTmJtFvlLvWLcmxol/t/TdA9n0QR+CIfpNMI0mWcgo8/OHvCgSrflFZ0NO+ei+KN2wpBej
# DATA igEPwcfcmgp+WCFfWamzRgVGAWpu2KP56QMz2yje9PhxbsVQ79rCDkH64z2cjKe89ol9eQe3bp2cnFRO6pU4ObrlV6vVW2qDFzYQ
# DATA vR4/xI1Vr+q1GvQPL/vC4j3ZAEjf+aInA1n2PeHnaj4+D8kF8Z6perU+aHSx8fHubaY94d1C79VaXq07qvvHne/7jeNadUT/7Xy/
# DATA 1vpp7uGhP6wP6/IwsphfFU3JQ4ZPXsgOTeRpMs8liMdqfxvfmG3GIsPtLfEL75vLdtepzU/mqr3ofJDt6DF7AMIBr4UvzQY8q0q6
# DATA Va/RaHr1bsPzm9Vxvep7tU69XK+2vVqjnq+YQWvQC6urtdque/VO/Ue1dmvs+7Vyt+n5NXq82jmmv+8i6WbVzycVDoc1rmOeLjzg
# DATA 8n+r0WxWm2F2sWyavr7yUqTaqR03/NqkWvZrDbyy3O1yZlRGvJpYxSXf4PtVz2/Ujmt+fVyr1bxm50d+t/PT9xr1rlevkfn4nXGt
# DATA 2i432j/yW5188Tr9bhgEK0m2m1Qr3VHNr07KrSr9c4yPDbpcb3RGtRpdbjbpn2P6WMh5r9WrNobrct7YaKlq+yIZ6gFOKD5SkeAD
# DATA ZeGHPL8/UJ3lUE9tD77VarZ6dVww0Sd6hP93aADN6hX/4FthLWyG7UMVYzv4VrPbarebh4IwDr7VG/Y7fTzBYWf6edCq+4NDWd4/
# DATA +OSV++FRHHo/fIemCx8FI8KepXu8fSylobCchkmEZ/WQttPtGJ4q2G1JkCkb0g8ETXp+PujcESBgbjfeSM1vvhdSn46CkiRdWJo7
# DATA LAbCAM5K7Urj+KTUlkAYJ6x2yu0yvd8a36KZaj7FYqDchnmqYVYf0DH0vJ/I3TXLoUqBnHwD/E8/wk6iRxdYHsjWAiQCWIBFErSq
# DATA XgzceAjRFjdi5KMC1Y1gNlfa0krRzgN3KrK3YmMMG64TqTxe7es/QVf/5BXs3qNBIurPeSf5lDdAen8J4jLvzl2zBbLy2SJMlvd5
# DATA X0Cc7KX71r3m5ntJEiwrwySe7K1/7t54TI9az6q9fH8VLkHyqJ9BD69gOyDllueW3qveJ68c2BmchBOc8haBs/eC2R4nalTJmTj5
# DATA QbgsecNgPIZx73uPQBxA/5UEhJCf95Tdl0xA+/odquo9K1Ovguts/9DoF7OOC710MR57r3l7kovKKEjxsn26pK5QUnLlwMrAgYej
# DATA n8JpwLT+h95jHHnujyhX6g0XSRGPP7ZLzYfzpdhKlPaRfjyVx/UPh6oucuVPN5S/JPmGlUyPouFSC2SZasEWmzVlGeKQ+Gomg+Ue
# DATA Js/7pilCUOH+5d4nr3xLIr+fvEJJg7QoHEMMtoK71ekMuhHfDgtJjuKTjWkKGL1wmtPFZC8a7GeleX8x6YXJHqf5CegF6deKrs3c
# DATA owO1iXRPaOGQuPBi0Js+eQVfb1F3jqaH+piLnHF5Jcv9IkH2f/jhuxXZcfkDPh5C38EC570OLr4fI51PS94jJPwYjSGPBnZHkqff
# DATA GofMu/HJKwFXQ1DB7j9w3yRjfNP5RW+iHONSfxz1H1CfwtbTj6JJGC/me3v76OPIVBIeE6jIMkXpQGGe8KuqCskK1jd0K2A2gZfb
# DATA 9RRPsaF5bzhFwdE2eIAJ9SYgDHnrmDL9ruJsoTTSRW8SUUOWvPCYm+0uPcYfK2Cfob9vysasPdXUnBBNx2kq9CPohETz5d4+pT/F
# DATA DY9VVv8S2fuxHLgIjsNPKZMVevCtoD/aU5s/+UVjAs1pIKR2PLpQhvAV+fnxp+qNfyEjYJTy3z2+gd6on/vxp7qVqP6xOx4MoPuS
# DATA vlxfMmcm318hrzJeDMJUZSMbEOlXep/ZJDe/p0n00cLW1jdk7T532r0leEHNM3njxztfI8O8L8WhAUY+47zR40Od1b3s8TVtw/aC
# DATA 9+niXEVV6c87VAcVQO4iUE1T271j5AIqxXe8tbcfeD+uVPjzoLTuDtNQhIBTFJPzwcOrVRjJdK6KMLplz5hqNfvQF7OB3kye28Cv
# DATA 6v11te19/R73Q3lG0uIt7anazo4zoQQojsMK9/DH8m/evM2CV97G44eZgfMtqW42+slUinl4cxPKw9SGJhU0IhJZwQCfvLJuJ5+d
# DATA Lf5dMsYfJQPcDJJ8Zg/yux6J5ds6E+WTN7aNKgiSsfFa+GVbtg9UXj4BFeiEsIdYm8nCJsvZUJ86A8p69FfCd9MjmgwC+ngM4z3z
# DATA XrpYsDLdWzbY1aE5ULHesmA2md0o29H1A7hqPDR/UyO53EBen+ZWDMb4Fv29ONxL13xHOFFN9XMlMxMyp/ya1KL3t39LuYZB0Pg1
# DATA 2aM/8bvxSZi8QZW3Z6qYOkLKJG76lbmnCSWh4GzXODFB91UPPatDoFLzRkcXbNNg8kaQANF1e9DM5yazRC7Lvved73h7Omt37uic
# DATA IFOckDEBU2937qiiwH5xiyzr0Zv/grMg3Y0/7ktZXn1VGkqBHawc6urnLxncwbd9uSNLVuoDo2M180iK8UjaEDeYROS3fXVPwX1I
# DATA WmylnMMwZcdBLa9bdE1n5H6EvmgZBYpj2nFrB849RC9CHpWZUiXrRPbzFocbFeLY279zlzHjJ6+8bQ6FoZu8ugfY98kr0vWo/N+V
# DATA 7zwH5O4+j9/Gtro9f/9VFPjff1f5hP43fVPPkuN4zqFWL5h7NZqxvCoJ8GEzSoAeWv8eAk+38rdm76rxu/7jN9aDOkM7PNefSOeW
# DATA GWB2INMdzHYHs887mO0OZL/QB7K93HZjdQ76mT6obSJn/HPuBODYOr59f8ase/Bs0QCyJvr0dnY7byvmc3LP1nnu5+VU43nELXag
# DATA lPMvEee7t2mkLXZDvUiGbJiVio6sd1kreHIhGPO3/EH14uKVdOl+jMqVNy2nfZ0NFce++4OVtS+GqYQHCgf/rWf4C5eDK2B2l5v2
# DATA gNodfDDUXsBDyXyJTcXm+ZnwBqSjgE/Eaovy1IYLmhbyceRFj/yah6iuhzkIpfkZ54N3KUVxUvF+MAunfM53yGf36SF1mJ+N1aO0
# DATA RrA6sklPtiGw4BPupjdDq4ESmiregB2Zd7xCjFvzCPB5Ys42oQUC2Uc4l2ZoeP4Kx5xhcDjdzcoQ3gcLE+71prjM7Efyjoh+WswA
# DATA G9KKByzFP6YMqeIhgjzUYwZAaqrbEFyOmQJguEgIRSxW2RBezMO2JgWH3hx6Ow+95S3M8es4fp2LwraNAPG6eHfuYwubRQeB1yC2
# DATA CeI8w8Dz9DjetrlL7O7zbLq6HJLj9Q/GH1gUUVty9DVubAxCgmM5JqArWUUB9yb7tyUmqjvglNej0EiSmnnODFfZFY6K8faPSpM3
# DATA EWkubCo+b4jCxUnA+42aajNJOOPdRxUZ2W9xHgtZlSiEMQd82yGj+imTT3PBZLNeaV1hNiUyQj/rKA1fuC2BVpUpfY/JlHnodswD
# DATA fpY5H2++Wzvwq7dvxQoVFu9pqnuaW+6pVdVN9CG765ZkKyuKwuq6NtUqGD2YdYO5TXlEsIGfYCCRTOi9vCdYlVOthsJ7adPMLsnI
# DATA Ex3zi2bkp+dSA7ckCcyfVG3JOq2dSnZJ71AzV+5agDPAhMwaAGxqKgaN0u0XVCoQvxhA+R45QxqfBTTqqLXV/+Fjwyn3fAaKxtFG
# DATA ieDIindvMPD4TKyCBal2nxmG9N7FGopi9cREwHjaBejXJdDLoFSAOI04eCN2YdDbZovxmH9cYBmWnHqUaPD/wzQU5h0hsRHen6gX
# DATA URULVb0mkdI2jwXblLNAsATAgqE0RiLMa6IU00Iq0lQGP81yxXh9DAJ9a5SDD+yFzJfJlcYDvDQJt8aLj5ptB+iAswPO5wHnAkBy
# DATA yNkh5+1w+BlgrPyI3sadIxXOvGCgekMGmwucjXAuhueNGREfhHNq0OmRUNvlqRdFWywewm/FigIyY0oUPsQiSC7EZ7FdUVpBbVm8
# DATA Paoz/5wmctadnXJcl5CZIakEgsE+JfAtBpJdJsOOh0Ns/wJNH48FqTeKT+hnj1pI3CXXdcVT4AKUlpS7Y/hdjDPxkAcGrnOLvlJi
# DATA VlycvNObBxzNvJfAXY2NpzMlsov2Lgflgj5hHBBpntCIlZUMnrfMUwbZEM2SqcE45e1iQDoo4hFhsVSPagNqvBGNZtxKXEw55UMp
# DATA TJlUHGFEgk5HMncSEKPjZfGEUONcsQsGQAUPPM0UsqWcbwZLHom3FxRtKKFKtLEu430VfxyGIRVrEA2Z2o9mdwBqIDjEHkbsQyCz
# DATA mssWDNZRpl/QFfELQ0DvI5bz8VinEAkysmJtWgQGyRR1QQyi6y2WYtTLOewZm0S3FPLDMF1TQIEVORNeJVQ1pk4oleOWJ2CFh5GN
# DATA 0QXZ6yThOhCLJi1pHAmluGAQ4eydODrBqYpMkqz3Q/C/DKgSCRcy9kPxgfMWBCb4iQcScdUhZRY7g3VP5J2CJ/VUWlOdDqNkwosj
# DATA 6+a2XKiPqG5kPg6t3xmOkRJMMmzr1IMMes4Wv1OJX8v9VB9sjgQF1PQ8SAUL8+jkvafJPWl0ZbEHhtJK8tvEkKnzPGB4jKkBAV9q
# DATA 6WAxjzBsBAnzdE0U8ySzn8qAAn0pCRsTQsB1NaXYWNq/msYnYp/oJdRFMEaCsFUX+M2Y059jXyVqW/oiFWiGUAIPjezbBJdYcQV0
# DATA fmplbGmIxkakK+HpQkLNTdVHGIkqTEpITY4D0tiREawwyOaGYZ4iTJdFNlkzn7BpZS2cL5j5BUT7jx+XjIbO/Agiv8nSVtD5/85+
# DATA cfr7029O/9fpl0oj58vTP9H/vzj7tXf6r9C0oR8+p39/vSqd8z/oh6/opq9wP4vf/OnsV6dfevTlt0ZE52tKVC7zVwjt/PzsVyXv
# DATA 7O/oOXoGt0E95xt60x9Yxucf6AfR1PnD6Vdnv9SZ+TPd8nsR6oHYjtPSeQ5mMxiUcXyJBpwe/ZnnSLOPwpjSSaK+hmAV762Hs7H4
# DATA 5zGPiKGMDekomtFoMbaiEXpwxCriLMxiBtlcKB6PlX+il2qa362iOlhOVOmpnuKkdfLzGz2C3LSwzrqWuT55ncx0zK2AdNnl4gNj
# DATA 4Zs2d78r39mjX7HCDvs15dZjtbkVztQJ7OzYbFcvsYO195DRJxqnlIUYGfyi9hCQScMwB0xH5E+4HpluP51jplrYraylOZGEOZQS
# DATA zVf0dc43v80BzTU962nJ7JxfDKez45DAdSABLbhzSQDwkgQ3b8z5X4vv38n1X9Tz34zjF/NcrYdMg+fZ613XIcZj1QBL8eRfvaa8
# DATA q0Ie9LrJTK0kqsajOkvwUiV8E0rVpKpuSp6iwPaS0XI+mnAqcsCEK2hXCR7VZNlCJA3EY5aXWWClFizpc9T2XMVn5ZjcMDiO4RWU
# DATA 1ozOMV4g4ibsTulBjRjUubrDDC+IYhFiP4ARJ8F0bofF+vHMaew4jR2nsXOdGju7epWdpjm7ouQbhvyXQfxXAfid2o5T23FqO05t
# DATA x6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05tx6ntOLUdp7bj1Hac2o5T23FqO05t51lS2/GbwWXVdtrD
# DATA 5rD/HKntrK4976S5w7Wrag+7Mj1+V6uVY0hrNgq13mh18ro5YdgZKmEjHG6k7PU50XqLaUD6nKovyTBVRq3Ryov41KnC10gjtRte
# DATA w696ULepNbvjWqfq+a2Cak+r1mx2eqtKOY2616h1f1TrNkaNzrHvNye1ds2r/qhWrY8a7eN6LZ+Fvj9o9HprCtHsVLNC1PyuKUQ9
# DATA n4Df9QfNVcUeqliv0fZHqhYt9RzzwIp6TusS6jlssZZ6Dhl/Tj2n2egEl1HPaQ7CYS1Tz2n5rVp7YNRz+p3ecNDN1HNarWatc/3q
# DATA OcrGy2zGxi/URUFHu9vcTesCVXX2I6Xu8Umpw0gqt8bU7I8Od1baKb5NBbjt0JZADHUXjhZcjdyOneKq3I6aaHYMWEUbH/JOjlEw
# DATA iE8Oqh6iG1VPt2ROoIf79eordNjdQPO2rJ/kar1wU26tTNx5QQzncMN+gFVvpVSS1kVqZd12S8pqqFGuTXeUzDIaJn/nh1LVmLFZ
# DATA xSfX2udgxFzl2Y2pCqMnL0AhTmXHqew4lR2nsuNUdpzKjlPZcSo7TmXHqew4lR2nsvNyqexEQ8FvWPeAxT+yv4nt3FEeUzku+a3E
# DATA trh/+NiS6Xkk9YbKuMPJ4NSRSeZVegLyO5+88urqO5RRH2qHol6yemN2izqgQXcxzj1UIkHv4xiX9HyG8uMln87Rby1mqeL9jToD
# DATA bx1K44NnaGsyKJOFsr6Bfnhtm8e/oqowmNkUlRenKvOH86zMNDp+8sq71sk7UwwaLlUJZKJbOOfjjqC7I+g7H0HPHwhzZ9HdWfTV
# DATA U4Mb+TafhTPqBRvP9RabnIYjf0xAC2NOM7YURXwbDcIgzUm38IloMFtCuYg9TUrDmZwT1kwqvJWucFp21zPoXATmZ4QvZ3I+RQlK
# DATA r0IIdSZ8fD2mXUT+1hwGVbusVvnrFXaFCfInxQaviMP1jxmfubnC221B/xlyOiZ7UWpV9WaWdwOImRpdPuc53q07zPBpP7XC0A5E
# DATA icOdGNDkPiZ33UToroZUTut76vPmu+V4PbPc8afNd/KYq2hm++Hm+2Tc5vLzpy2k8nLQVNO5Cw612dzhYrZwuecsAfFzm9Y1+wXR
# DATA eh7q9DxAPuk6L9ZZgWyTw/pmFBBUzZaXLLg2/vM3/92Uo5hxq/5nTFGKMWcczDL+VbWUyHvSkgUoEoDRYqZimIIJnrmowVYakRWy
# DATA KFMwm5FNMr8uDczofTSJnc7l+D/4WOfgP9I8tMxVzYsfmmT2hIxbHRZXMS+7Z2Ynn3XXyA5Wm8AZLquimJrRRy/pAseC2VLoXksI
# DATA oMjaeqEmygz1og309/9zcwNpo5fmeQfNQIac6gb66CSmPprQwObpU36pgiA0Ji2miESSS5pVvHfIywPkTOJjIaSgMjDhAIgNjkIe
# DATA VtFAsn9YtVOo2S1Uaz15q5gS3Fi7mGHhos3yj/9jc7OoIUZaRehA+3FCkxHTc6ZqIiyXeZrTY05X5lWWT94sQMcaCHQQBt8hjeHx
# DATA iWqiPI5kanaGxTk/aF2O5gDRT95KdolurKGycfnCI9yvN7eUHuOlqT4OkonHu7uyIe4E10QcZ3AMLmxqmSNqGF6/wFgXirufDoRK
# DATA I2T2WPBMh1OI4EgLqNlAL2TljmgunBzYHWv/zKoTT94+WTFurHWexAP93/+6uwd6A042TMQlWDzgE8bVlK/kgULa3KWCMbOXB95k
# DATA Qf5nHCTYJzcDfTIq2vuRgEflYAgiQcNAug1a/MlbIpfd56Gr/NOuXeV+PJx7PZh9gNbJhjX4+B5V0QRcNuCM6ZPnweSAGaGDwU8C
# DATA 7M9RFp+isRLG49EkGuO8AWoKLBWE1D9bRMJWAxZEJlaRBtSM0FfQVXLFuFQD5UGgRDRtEGiuSHXffT/WsUfNKcSzDxUTjBNRZYSD
# DATA jnkQ1w2riH+eRDvo5SB3ceLcLpR2iVCai5y9JJGzi+p1PxPsjrn9l9tlu2XOTY50jq2ahCiPOKi1Ubn7GWWBfI5I087jhrb3PV6H
# DATA ivdqL7lyLe+1NKKbFL1XS65uM+zYEnzBJKji1QwlNgeTShI7EjbIk9gELrIgk1LtUwHhCUS5Dc1f1tAlb5GKfCloASkZ7IyQIqRF
# DATA Luw1VqP4udkmMz7NS3GBv49I1/QIooEiMC68PYYK3GIW1MI3ijPrwNCJAlZnpKI2k6jHMRNCrHNpLcx7gL49bMQF3+Zxzh5kM5tU
# DATA Fm9XBSfqNOvwwl2oaws1XHmZwKOdhIOPDj7uDB9tW3PrsG4d9glR40aQej3rsO+J7qfNFJ0pHj4dpYqbUAnnvT8wLz42mFvmVD9l
# DATA 8trq1pX1wmwhKVse27S2aC9v2Ks1m+4vBNoLSwmbnsqFf3Mx7U1PFMOUxTDrpueK0bNiVHDjymmuFXiTFXIKcxpEA7YHWWh67bam
# DATA r1TNou6FfrnsORUtcXXOVCudFxfBcchc6+/ZiMrTuvc0qNuYSkJm+tU7qIjzpoLJMteBnl8JcSw0zVkJdYaRPlVINR7bbwln2p/I
# DATA jJMheKhnUkZEkvqPWa1aMFSg1OgZPPemHkgwttju2VMEITwBMJBdPfUxkLiMPbLuOJDQMu8rp5yAuBsLNOqJW/Fqw2XzxvVB48zW
# DATA sr2F0PHUYxS1dKGFz9cAf3FQsiUOyFRI8SSnDfjflYjfN6d/on//ePoVZPi+8vCNZfm+gdbfn06/hCjfqjrg/zz9Myv+/U7d/dXp
# DATA 1x4LBf729A9n/+fp70+/OPs5PfsHlejXSkLw67Nf4Br99s3Z5x59gSKhCAFCmRB5kOcgWMi6gX92YoDPA+rPjd3D8ISwA0+iZwGo
# DATA a5UIAEb1yRD0ET1QdmkZEBr4sCp7T8nqxj3WPFDDc08PWnrMXsz4NehCnB6BjL7ET8L5YrZVAvAeqC68wSLFZhfqz04AMIf39Shx
# DATA 0/p/q81yfep/jLBYYSW7NWdvRT3zW+EynEUhoQ19/1vqggeWIUhox8kVywAyexhLQi/m7P/VGS3qYk4JcNcmvHopQBprsAhOfX4a
# DATA DTHosBg8izhju1wSPwSHTshnlwXKA7DCCmlw68+xhWHB1P/yY6o2n+i9J9rQJKRKSJw1bjCNi46mK7KAu5vlZqyz0vGeljjg7oVx
# DATA IoEOIVwdQtDSgJcCBi9HEPDGQME1YIKdIMGFEcHNAgIx0WJ1GBjwzPSq65AEtEqtlr82ZFGLi3H44sHSO0qCwSJQon9ptvoAGsP8
# DATA GhtLDeYXJZay6RNL88ccesJaG9MiprOwD89voNhO4oDGrzMzNxU4lX10VIFDyJexAZbjYRnGyeMs2VDFA4stjs8GghwQo2MFPJUH
# DATA pa2G4s8SupTyWqpqbQXfZJGQM8s3muqreO+HEJCTC7Jp7/4CMCSJF0cjbzGlZprLGXZ+cepkBJ2MoJMRvEYZwZ3d0E6TpIsC6hud
# DATA I1xminCVMwSnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhUBZ2qoFMVdKqCTlXQqQo6VUGnKuhU
# DATA BZ2qoFMVfGZUBcN2OBjWLqkqWOv4YSN4jlQFiyvQO2kK5sXzug1LPK9dNeJ57Xy9DvphYzBco77X8m31vUamvtfqbqzbrGEmtWrH
# DATA 82ttr1ZreJ22122Wa03fqzVq1F501W97nU5Blq/d6nZ6nXWyfLks8z7M1fzSCy3Jw1rb5LeZF5ishq1+e83zvu9nz9ermWRiZ7fn
# DATA 6/JKVV9NP6uv3Z5vNK3816363vH9zY4l+dioty/6/lrLbu9alv/6jvm37UXalh9v7PZ4q20X3xZ73LH65RFV/Fb3ou/P1151h9df
# DATA RCRSOokWiZSxzBKJ7LeDQbuWF4k0jxiRSL9a7zW7OZFIv9dot5qZSGS/OqgOhkYkstFvdTqNTCRyWBu0OsNrF4mcYjwvpw+W2TqH
# DATA HKE8Dq9g3cG3Qh0aczF+MK/ViDAHfeRlNJvBtH7NHhZV4XYyFXAX5fG9lYp9p0Y5uylW5jKqFz2ULqK0oL5HVcmjXWut0rJUDT27
# DATA WtRtnt7Vkq8bPWvFPvlcoLUg6Lhlh4LajyDlKKf0wyQ8AOnlZpVGUw+lQnG3QL9iI5e2thcHU0yTCR5cMROBT/4uNcUpOBVIpwLp
# DATA VCCdCqRTgXQqkE4F0qlAOhVIpwLpVCCdCuRLpgK5KuI4CY7uAOrRqI4zZlTkW/JVn2RBJSjJxfdsRgH0qlfpabKFt7Ehcq+2/+on
# DATA r/zHbyqseHhvLc8AP7Mn6QczOWyAN1Iy+yYdH+n8+xeSzhvo8Xx8aRJMF8OAefrlVJecR6TuPJOjbzhUFYjkQviQbuTDnwQHUnJt
# DATA OYXE3Bkdd/renb4/5/T9miNc7iy+O4v/JGfxN/JxXusZfWFEjPkgcnbcW9zKa4af8+nTx9wEV6d4O9ComiwM+YCsQp17k8m+UknU
# DATA PXTKAZCM0E8nYYY1c8EwWrabeSbJSTSVda+qYp3kVSDFN4n9NvzrZj1F45RtU7lovq1ETNbtayb3fnNd5n0r651cxquV5uasG39v
# DATA Z11fVHa0NwiPkpCm6ueUwErLlMC+ZkrQWlv9dbv2a/6Wyt/I0Kl7CSxaBojnlZ3T8rish0h3JtKb9RH3HOzDvGm+vsvQqyIcWe8t
# DATA s05u38Ak+0KfL80dpnMZSuRJkWc0JpGlwTf3liLlmBuXNO8A81fo1GgcIRCoACLmezOBDYMIcz9+DBzCTKlxEizF8Uhzsu9PNbHG
# DATA 0SIgjzMPQ6YGV8QWn9EAR/ALR+sVKciaHO1A4PniHVgveEWHrB2yPgdZF0CTQ9UOVedQ9WZtpWeJ+SrfCwJTX4b86ofQ3zNsR1jF
# DATA zriOmE8GIfGS4W8S6eJwEqUzpqDxPjLqKgzemTcnRGTuJGRl1pKn92zAK4UzLOMn9Ajsp4io8wqOK2RX5j5y/W9HivpoFCfRT2ND
# DATA eaMY/AMvDYbQ1wkTAkVMwWRaJZ3FGUM6UxQxaZSaRYRBumTPO4onIUh5eDZBuK8kOhlCxYN7yVuTY40AIXiwSqm2sIqg2MCxVWHD
# DATA lCGHbQahzvu7IObJD4DYOqFYe6AHmQ2IBhMtpgEDG7Krivd6NI1hQ/SMltnVQGAaPpwzkOQlFVSQGkfjFGErNcIqCCQmMOGXWUKh
# DATA 68DE2rL9lS2MMI6PdAk/xIlmaTcxq9ycLcKCLNg/ooysyOguCIXXeKnY8nnETx+IpWV+Q2+KFPrXlPlfh6Bq50JoRlIWPWW5MI/P
# DATA gkFuG9U7T7cV6gOh85JeES4VZRY89WzCQ5iUUVjBhH62l7UHBwAzcBrMDWFY5o+oLshgqYwy4VR8SlRl2OU6xv4SNmUcoUlsg16m
# DATA iI1zbh5SAnMCh9EAarAV782YuyTcn2EmAwmcAoxDDH6JlZsVBSRGVufyvpq89ALV2AuLQd+spxhNUnNFnMRSLmiSfTU5yz/PP+an
# DATA XnpxKjetqvIUSI1n2VjGigViuZmovaLZf6L31YzyxDhYKunwPFRJaSS82nf67EJZrmcQTWT8udo3YJvi3fe170CZZuG0H42v9i28
# DATA h/st3YP0Epo9gl7t+5oiYDEMzZ4h6niMJafU2/LvurUYX5sG7Ys3v3JKtG5qtTtlsJtIvfATqYtKzz5bFMJmT+91aJgWK/vKFUzX
# DATA MB2fr186zikoCAcwhyHzvMJb5HWfLR7l55FCdEe5BS+3sVyD8IxuVerFTDYqK5PjbNpb8o7A0JzNaTAL8wJMgLHVysxD+zQFtvlj
# DATA hbUVk6Z0XpiVZtGEQiRB428h0M1ZLaGX4/B8ImnY5CSYaSGHndpgTYt+kIQcUc+xYadhmmqtwpcIumUKV73gQZjk5K3+5fRLqE6d
# DATA fX76J6VB9XuWufri7P9guar/7Z39PWSmTn+7Km71z1CrYkEq6Fh9fvaP3unvzn51+ufTL89+SYl+VfJO/41u+SN9/zm+e6ffmNSg
# DATA mrVZ8Orn0LWi/zpNq+dByZZsGM8j2EAGxhTYAcs9i4sgtBWxJxggNAG6cjU4YU4mIY0pBy14XBoqYZ6BXIoxxsn+WtHIo5Ej5UjX
# DATA Vgmr17GBFv0kxGDhBKxsACqDwE2rVxVb5Pq0q0AJPSi8d61kFZuYufFNNrjrEasirzdTm35hpdgkHA+CJe8jJPt4EDrBqvPa7cp1
# DATA ql5HN+AWmIUJzooyYz2O4w1ZYFtOX3qE3cFlolZBrC14er0fZPlHSTiIQkSjoVFAY2qYINqVLaeocTGaEhxaSA17k0Uq45nAsKWo
# DATA evejWbiiYrWLpW7GM4Wu97TUq3YphNOtcijg0ihAy1Rdwvm/FJGnG3L8V+73d3L7u3r9m3L6Yoz50hsn/7Q6y3WoT+WL6I3C8Qzo
# DATA hIAHJJhN5rICJ6PlfDTBiqwU/UBcLYjeccJlzh8gLY1qkdVRGjChZvQOAfzgmPxkqqsjEWoz3nqANdlkwVyKlP9JZHSBtmtPqd0R
# DATA iDCFWKIO+UyXOGLO/QZnLiEOCxCwPBH7glQgRBn9f5CDF7wPUG+iUFJA/BImUIDUFP2DPRXAeXqNfDGPQQ/VZ6UuJzDlBKacwNT1
# DATA CUyd50d2msvsDnVvELVfBrRfDWZ3SlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack5ZSknJKUU5JySlJOScopSTklKack
# DATA 5ZSknJKUU5JySlJOScopSTklqWdGSapVb7T89iWVpIbDYXPQf46UpPIrzzvpSNmV4re8ervzWblRrnU6Xq3ZKPtVn/7WvBr90+h6
# DATA 9DVfQ/2w06s3V/Wgum3Ph+pT3atVO5Nyzad/GuprQQiKKrna760Tgqp1JWEqf0SOW0sf1S3ppXqzZTW90kESUaK8cFXYCMJmuJLR
# DATA Rrvm+R0qdtOr1f1JvVOuNZrq20o+w15vuDaf9VX7qja9RrM5alVr79Uavtfo1EZNzRdnaWA1G364LslVi201KKf12o+6jUnV85tl
# DATA +qfWmfj0GmqWDj6X/Q59Wf2h8NJOp1X3+1teehGpI+khWupIOpslddSrtmv+IC91NOT/2VJH9DUYVnNSR8PaYNirZVJH7R5VVWCk
# DATA jgZBv9ltZlJHnUazWmteu9QR7zApM/SwtYRUZvOzzxo8oSf/pW5uTwZsTSOZGWwT+WHPlb15B/WhXBCuZYJwsvS2KlBkpb0akGcP
# DATA K9vm6KHwwa7iRBpp+MUEvAv46y2PbXfeG0WIrBa0Y4GeQOjN5Sk0bhut2lZNm6+fzcVxSkJOScgpCTklIack5JSEnJKQUxJySkJO
# DATA ScgpCTkloZdeSWiodIT46BUVuHRyZ/hduTRaDmT1EGI/BG5KqfkpDRhR8tWluboMaURWl7X60NtIlxWEhq9SDR2xPtDHlEO5eJIX
# DATA IlK/36fk+ed07c/vTEGKBLBA7+P7lmvv+yieB2M538d3vRfMRxWOG+wNXz15NX11qW62dYaykyzuqLQ7Kp0/Km2da3IHpt2B6c1U
# DATA fs/AQWqcSR1mZh4svQC/5+jN58x8IvaMFjAU4bCbEn4Gbd54HJ9sP+s7iR7y8eNZEsdDff4YPOOmo5L/xVaURRKmT8BtTh4xWaIo
# DATA c6oSlE8ft7znpYsZBtVwoHp0lBrlI0I2StgoIYcH6wSd3jiaYxEnpslDykzYImTSTxaT3iG4YaIpn8dOzaHqIYK9x3x+92OEcHMM
# DATA JglzuguDdtqPY36iv5iBZlvONW9j0H4DGCJZyj46j11UVrQhSNbBAogkuVWnYThI9XAm5U3nicBlasdRPB7wWVfknApLc2CmA0er
# DATA DPHbEWV5vGSicFNtpu2EWYdp0nEqXbOicxkwkRvHcxSdLvXik7EXjNOYDwZvpQh/m8ybu44c26a3honVeEzY3GO0ydWlb45SfYr+
# DATA BLaI4ZnJfcY434txvOIxo3o2kvexISUEPXo05pO5OBufVrw3mK2ZbdfTAjUwB8o8UkVpgwE2AnFa5hiiYvUP5ueRunPNcZ5PyJEY
# DATA XkFsR8X5dw9HafAy6jrBhF9Hjo5bR1HC9xdzaVxsq5mp08DCE2/Oe+PKOFIqXDCLn4KmnsVxUsNo/kDSk/gKp0jQcGxXSWTOcwfJ
# DATA 5HK85q8LETWqjjr/hYnN0Qmvmtn8Q1Q+Gm+I4LSMTtdAaJ5pWwrhEZqCgaiX8RFcA6e5YWZkUDNVfQ/DLHzeNVCc3+Nh32AlxSZx
# DATA c0zgL85B7iwRN6NwM4r8jKJoUm5a4aYVO08fNk4/rm9acR9VkcnhSHb0lOKZ5wa8CYlSCaTRZY58eXtH58li6gfMgGUuZOoc1csI
# DATA klY3y3pmoT265fv6i7f37fMyaz9oMpy7mKl4dtbludG0stzdVUGV442sUDKe75BLdXsm8aq+5yDVStbsyqznFVK3ZE2CnvRzLiq5
# DATA Qyb1gyaX5kKGayvt8zLqb8voRiFUmb/CW1k97flVQ5WuFqV5siPDWfo2jS3UO7wjMxcvea3Otz1jt96EIHXq1RvqnhPEp2mWTxPp
# DATA 8CjBQMlPacksTL9FN4tv5OGIvyoeNpmZGpHTiNlqo74Z6vDG8KGsmegpA5bBMKlHWgUqM6bnssYyTWCbilaZPC2rEJj0Z9MSyZ06
# DATA fRBqFrQdVE5fHOzt1Hcc9t4ezXdA+4UE2hdV2XnKRKi8AzjbILsKQG0RGiYdDHQE2/CFShE2q9A8VfrU54JWkP97xZpGBaLXq1Y0
# DATA WqHKXatntAN5rbWPOqOwxbcQxJVxMCwZBR1GWYt0pABWwU6xU1xaVu0Wvz2q3307ibBug12KHEWkS9Cojx4Cw3D0X85zsdphlIc7
# DATA NIHELDBct+yiWDWFyFT4SdVBBt7CpSBPHsDQtNSKqBrUYrJr5/s+1qyQc8J3hZwL7a5ZVKHc8fqF6RPCMaqXZZQGKY6TYXu2tVrE
# DATA 9Km89ISziFsyjG6/Y275WNs0ZvVfzu99rASpBTo9fQ7z5KhBfmGPl0zGZtWP8qjEJ7ECgUWwzRmll62r15eGu9NSDiLg1ocOj6Ud
# DATA 9E+nX57+4fSbs5+dfgXRn9Pfn/2KRX2gHvQz1vD5nH6DutCvV8WDVh4+/dPZryA39LPTP599fvrF6e/ox1+yBtHXJY8+fXn6dZme
# DATA +ApJe3zPN3QPvUOkhTaKCVHqeMsX9Aa60QkKPfuI+ofgL+N1Yh5NlFrYsiQLgrgkA63anZqER9Bf1nTOsvCv7NU494RJm3Mq0zQa
# DATA b9UQemMUCKuBRRnudIQsdK2GhJtWElrXLtenJsQbAkbxzNz4sbqwXlNoGGXD9NvR3ESCr1hNSESNGS9IrMhS9HnZdYR2abErVxO6
# DATA 54nwOoTAy/NFLzQtLxH8CHtoJ57sBK9478VkAVMjhEiNeAy+d1B6YI2AOTwAywK12SXA57Fs+kgQPpywHqME6xh8iVgjSGKL4kHb
# DATA TXIziFnTz56WdND2IjjRIOfpL+LptU7QJR38yxE6uynnfi2+fSfXfjHPfv2OXcxytQayja4311uuQygoKxlItCiBdDXPc0TcsFlT
# DATA b/7T+V2YsvMhJ5YT0Q0IBZiIf2d9EyyBsdqK2hLKb5kEUypdasotpTXJi8zQZEZD2HS+k2wQ8NUcB/lRD5TSMKHRLnP6kSz364Ut
# DATA JMNkcixiZBSAklCqykgiL0VQuWR5+hgyP/FQpIvxIjJE7/4cxY444hENPepVD0QN5YQGCuwZRB/kDQYJ6k4HRJ16kFMPcupB16ge
# DATA tJtP2VHU/HzMe8Pg/TLY/Umhu9MOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCnHeS0g5x2kNMOctpBTjvIaQc57SCn
# DATA HeS0g5x2kNMOctpBTjvIaQc9M9pBYXVYHfqX1A6qder9ZvU50g5aXXfeST/oyBSZdxHmtWYGzXAwrG7Smrl7ux8lwP8i7ONLQZSw
# DATA T5tJGpjeoFZTCkO521vVxjm3Wzo/lLZH93j0W7nWpb9V+rfb/D5dH9e6VbrW8vxag661yu1u2W/4o0b3PR+CRe3OqN2Y1OrNcqM5
# DATA aq3LScPflHElYHTrKGdADb+GzNAbJuWaVz0WiZ4t1RgOe93Weomk6op5Up6bfnXUalTfQ6kb3eZxozppVBvlRpU+FSWIukG711qX
# DATA tH9xNSCxea0GJN3HUgOiYvTb9bwaUK1d7zS6thqQX210moOcGpDfadZbQaYG1BsOGoOBUQNq1tu9TpipAQ2H/WGnf91qQAqUrA98
# DATA 6LIWsJbyRNi4Vt6OQjy6GW4nu7co/GMmSusmRTqMhrluqVFpsP6Pz/o/q+tRrXymNLixhmnBLlwQqvEgKR9hagw9i+ogPCpZa+/2
# DATA Z8/vzh6WvlWvNtutHof99kubU+peMCmd5XQW9i+qSqQxL6KHK5DKWpHbvDiulsIlJlxO6YdJeDAIkgebtYeyGi7ZWd+MOQqwV2yI
# DATA sZNTEnJKQk5JyCkJOSUhpyTklISckpBTEnJKQk5JyCkJvbRKQkrp5yPrWFd2njt/jqsowyO6QXLKm+pIqwthRwC6EdR5+pMKi/m8
# DATA EU+YAH3lkDcfb8NSkrBVBTioEk/V8TVNSJs/KCZ9VCZy+qSFO+Pszjjnjtq4o87uqPMljzpvJB+8niPQb0fMdcFnaTkEWTw9q49C
# DATA P2t0GzfBx62cC0yH7FVRhqOUe/3JeRTN5lkzYGVXDElzZy03d9Mmaa7Vqnma5uYWqmt2fqB0UaMXX7gtWNawKMs9GcG1fuh2zIOp
# DATA TSHd4uWeD2nsU/JCbCe3b8WKJHDNEy2uLvIt3i1vnoQPmCvy3Mea/CIbBkwAaJg+Of/sLSnNDkTVb2n7hMl6MNnnl6X6vTBIFyCN
# DATA xsHafpBkBNX350LJRyNJHM/lBjnWDFqf4Ahkz4hHnZDPqng/ZOc2Do/JaDAAYlCdqLS5GytxmjgxxENJTHCy4n3ICwACjeQB5ltU
# DATA xH7kTpZoaGqIaJ6jr4aYVu7Yvpwj9ZIFznjjyHWAA/bgcDT+HPyBhNjIZrnxU5qdLdJZKPyHzJgdTBdDOOIEcylJELpIg2g4xJVF
# DATA j/nUI/hpSoxld9ZhPUVCQEWY70xw/aKc83X01g6+WvDV4dWXAq9elNv6KVP28Lp2tgC7ndv6HnkjBo0MIBnHphkVBesopFs4rm+a
# DATA 7Oe54Lu4DlrrVbu+cmrrtZxOl6W3zhb9NRwTRKGwTwhlUba5jNSa4c+SII0IavJSEL2u4r0uvEE0SxKymjCYAqJ8DBIhoXtJ4dxY
# DATA ZlQUHNncAKMIdUWa+JkwXEyYh0DdA3qDVgy5mOH8QBOxGFYnEw5/uRhPcjXjwJADQ4Ux1UXzXDQvP3ZuRFFPmdCQ9YAhXByPx8Kz
# DATA XxTsVv0kSDMKv4r3tuh0M0paR8+X4/KbJXE/HECNW6jo4uSzRSixnCfR574XGVFno8Y7Jw+qNQEn0VykpsWTeszlwjlYcCc/ChZH
# DATA 5DU/JDes1QJLnIDAElnuUfIOGDCC4RBBMQ6VZCFP46ffmcLfz0W/dqHUIsJJLxyABG0Q9hLyyKKKzC6USQCxQ2mrlLV4/4yeUeSA
# DATA AzIFxEGZU1BBg1SjCzDHIV6TSLBUkU8TBhiMw16QVLx3gZ+QTTJSqtxACYENAgwwkETojYV4bcTEeOuIDPljarEWSkg2her1Z9Tw
# DATA 0RA8b5MQa39Rf6sY+YhZrdl4pnNEcDiKbIr8MUQ54uHQOyKXpYso+yS98YIqtR+AsZHtGPLqwUmwlMCUzqdqw1SHdbj62A9QMirn
# DATA VC+pMHAjvsQs3IeK1hBUmAmfLFCGa8w5J6wxh/2w3ojXowyEG6POqtTsacS3gCac9cEzomoQTpmeRTAmpsJHUCZh+qdoTD+XdByK
# DATA C5CJ7fSDJFkyc+M9qrOA43YqIVGYF/E4reNzHDAlX1ZJ74cRl0rixIr9EiG5ozgeWOF2eWtMHY284VD6Wr4JLyf2jb68ZNZHGmNe
# DATA u7DYN/J21WLfgssj6eCKvzCaQjg+HFyD6Pfr0LxXdKFq68g1aHx/XGAhvZY3sbj3u+gaMsaQX5NtOako5lzt2/gU0MdGJRErRLMg
# DATA SrwHiBYHq6W7TkXxF2OqY4nLxEEyOEJs3ZaX+X+VjMw3LOoCdZgvvdOvTv/17POzX63qyfwL3ff709+K5AvfxcovUIX55vSP9PEL
# DATA 1pL5quQZfZmvTv9w+gXkar7CT2X91Fceff1CJ0W30Qt/fvYLJS5D+Tj7e481Zn4LbRqo0DhRmedApnGqNbtWYnGzMIYEtPLccyGY
# DATA fkPP1yTuccTbtuHklGgYc/cyvXCm3GUcH2VPu8LFdLBVZeYe35K92WnM5GZzZmS4aZWZ1Xa5Po0ZLqC563sgEqe6Hg+L9w3A/WwE
# DATA vbDfd54Ey6uUlqE+kBLGToTAnGYaQGM8E0NDOHGZ7U115aoyZhAaRATj+cSeQB2Cr3gKJPfRQ4/twvuQtwdI2PYI+yPXbSoX7UNw
# DATA tGumb7TZNJwzpzn2fpAPT1c0ZLZZ3macstKHnpZ+zLbsO/UY59KfyKVrOZlLefKXIyZ7c178Gpz4Tj58Rxd+3R5cbLFY7Gzb5FPs
# DATA MdchKVMsaKYsYzgnspxTbYaBkphB+I3pBhDpmlKTprJai2IY/Qxxq5CeOI4SlotBY2lZGSp5kOIijowbRWGshopjvYCIzBJoi2O7
# DATA kuKRbDPDNIE+9sYScTtKQj4PINWut7qp2Dp5f1Ah8Pdz9UgO4f+5ShILM+RlRsLEicU4sRgnFnONYjHn+IzdJOHPRbY3Cs8vpVP9
# DATA RODc6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0YZw+jNOHcfowTh/G6cM4fRinD+P0
# DATA YZ4ZfZhWu9FrVC+pDzMcDv3B8DnShymuOe+kDmNXS73q1ZrtUb1dP/a7je/T93yN9NrtdmOwWp1N36t1qlSh7WO/0fo+fc8/R7bZ
# DATA 6SldFm5LaStpuKXosPg5XolGN9/GjUYhI72w2y4m6Pv1yyY4qHb9dmslwY5/tTmsN2pXm8OGmM7V5dBuFGrLK6hDq1EumOCGVrYa
# DATA 5UpyaDfKleTQbpQryaHdKHVJ/Op6ygUTPL+nXEkO7Ua5khzajXIlOcw1SrNxtT3lggme31OuJIe5RrmKHOYa5Spy2PStvtzNt3Kt
# DATA XkhRXUhU7RedfyusF6S4Wt1G0FgrlrZOdKzZrFuiY5J+YiTBLJCiU13RT/ObT5ZAs9O1Emh2L55Argjd1hMWYbcELqJnJhhN65kJ
# DATA 3LP0zIJGq1EP83pmQ/6frWdGX7vhMKdnFnYGQW+Q6Zm1e61Ws2X0zAatfi3oZHpmnX4j8K9dz0xFPdSGBjMTkmA8YUkOUFjRC71I
# DATA beZnHV6pXLPon0+5qGP2vZBAbBSUJCeFvShrkrMDkbzIk09drfuenw0zfVm/S07fTpPjo3C3paLmLovTVqrFVWc7ZqJtJB929mUi
# DATA v7J6WKtbi8Tq3pqfj8Joc+U9lqNgEJ/wQgxW3KqetjmrbrscsOBZsZnNbdhPpyexqrarmzXQ7Do9J6Jh1VbBJnmy7DshNCeE5oTQ
# DATA nBCaE0JzQmhOCM0JoTkhNCeE5oTQnBDayy2E9khZd0QNd0dJmeEzFbrERVIXcXQPFSG3C+vmHRrYyGb2YFrRnephdJufOIxefXX/
# DATA ES7ybYfRcO8kmhK6Ihy2nM3j1wDiP4QoxuRHnM7+I92DZndYaI2FQPYafrfRbbX9busWZ2n/u/xHZaF3BxjwhzR7r/sy8Nb2Dwfx
# DATA I3lH8RV7vf3Dx0ybudf7cfXTu3foXfuHQvmGC9/mpF+tHT4OCawrLjgrL6L/xgnuqXzs092KfXS2IK+nhr3Hkj0Yxx3180/iaLrH
# DATA oxXVIPTh0BleVT/KAu3eXlDqUXMEr/ZKhB4zJK9KO47ubESz4wgNM45sg7wj3YPajd4kZaOZI17LGF9mBDhAjn4/w1aC6WBvHO0f
# DATA Sh3lf+dVaZq4q6H4bq26n78BLljl5w3cW5HT02Rsj7VknTn66ZhVHLPKKrOKOQzs2FUcu8oF2VU2kmJfA+vKh6Dj0gwg45j5Ppiz
# DATA yxCvPF0ir5tQp2MoQFclEuTFQy7MObJ06qFsRFLfc2yyK4p0NUuQrmXL0dW2iNExfIHp4wPmH2iKghiduicTo9MPrWjEtSSphwKR
# DATA NmvJsU96C9H18+6sCRswIdDzbmSG3Y9OwjENoufc61fVvVOCwIV7d5euY/NGL+cWfW5V6/5KazSIP0oJPYQDQ7Vn6HUIZBlaHIHv
# DATA RaodVpLbjbaHSWy8NF4k0PIdipwK+LcFNYLDIdOnk6gFgcSpovGhIi49dejekMXQO1fYYkb1uzb/D5WpTg0z1o3CiMyuTWujrmqB
# DATA 8U5qcy8CY0jmSxzodKBzFXRm6MKhToc603Px5FPj+rvPUkOcSQ5xQ3IU5m9ApxEkm0T9JLYo8BaMUBX/XUC9a9qHusUq951xilmP
# DATA Us5Qi5QwlVw/nkzCpB9pH8jINQmx0oKNCztz/3HJZnfvS7Sqt0TMLMQuE7hRI6Ak2r/kTLGXYg3/ljrvtgpRVXgWlsifFDhVmEP/
# DATA mAEgc4UPPkM6LeR0VP5kuUEIB3Xm12JPE/OFTpD6nEee1h1moLSfWgF2CJqiL0BrSu6LtuFADc7fZAC36a5+DMUN6i7HfPMb2dfN
# DATA z7AR4e4P8GELuhTHrBGehFBtSAInsQXe5VoYez6kQ6ujnZmkAw1KRruDI9ayuqPq0q6LghwQ74Yx/VyCwWxNyYJv9//z8/+rZUpR
# DATA zLaqWQXFFFUlGUgyXwoYI3zHngmaPBpJshOiaV8ZuGvA80Xv3mAAajx6WrSA+uhsZP08UWT9ZGiv4EGGf+IdWRFFKyYDm9JbKt7r
# DATA wTRTBZwOZFIqP70NRRi8pF4lJ2tUgvSxk0vVa8F6LlG9jc3Vm7NFqWXgZcHwVJB5MNb1fI/1ZMhJzEpSa3pizbUWYBPAPJqEtijb
# DATA bLzg2TPNLxeC6FkBSUX0vXvRBHU1JLSWjiBWxdAbl2o+vs7ilCF6xXsL4ot4zSBK+4sUDcQpyaLkVdSy6W8Xrd/Ndat6rq5VjPg0
# DATA 9M7xQdfpm9jbE3j1//hNHVpJA6oTLB5MoWd+Avkgsq0F1R21hUzxU69GDdpF0ELWX/ohzUEq3gc0ZNPU+54YtpgvFKBYJ4nPK3oI
# DATA bxx6r9t34AyhhEt4Jq02eVW879PXkA2Z2v/KDPnSVbx9hMhV88fkaGmSQUkkuo4NnB1Sxy8Ln1OmBQbuQLIvGNNM6lBWfFIZC+Ru
# DATA GCniNIGSHseEUB58H9ylOBmYMm9pYBIJplqUqiQvo9+whCJ540o/ioTyFHpkx1FMPUQ9HMjI82wMHq0LDR5/vYh45VM7b90IUsFk
# DATA v+TjYNhsgIyBNDCS6RCq3UvH0YzqkzsHjy0QOuPpTY/5TXVEEAyq8OrCxMpDk3cUzqXpuAqxkJjGkxAXjhYhDxx4OprKRIXGpfmV
# DATA DB/X7/zeYL8ETaTImLYZFiWsMT+JZUCWqsVonIqEphAlh1FC3u0EqWg7ZhrbyDD80nQdXT9RPZ+wILM64500NOG0Io3Wx2pyR2nj
# DATA iUmMhVyeO2CkYNkJGV6AWYuVm4crsmxswxVzRSrrLnUwtcCriYTFfwtUtOArdbcRdzxplMp5Wk8vQsglm225kIsLuaxRUHBRlhc/
# DATA yrIxgPJMKSrkjgqsesqxrbXgjaM5jjgzEwpLYkLFUnkTDsFkD/J5Eq7Ypy3B8CxzlZ+nn2Qd/JBVST76cvc2DaTF/qaPvueO13Xk
# DATA LJ91Ll8uBGMZDotyEitH0qX/9mNYh7xtOe3rrCiWxyzuZpPZc3usEeawnuMvXB61EjPy795nTG5MBCLIwXRpVq2+H59ADnmpbOc1
# DATA jy8sEJ0iVPWa9wbdH9JgCjAEEJIh4dcwCYsmbHDT9ERmD3NstPN46Zj59yOl6Kq1qSBGGxA2gz4uuMsIePXih+GKXlTeWt6OWDCT
# DATA A5BUHYv+nAopzf4yLDnZOpcx63HbKpf/zLKU/wuSk2e/9qBIefq7069Pv1hVuCzc+edM8BL3l7yzn9G1r+i/35x+7Z398uznp1/i
# DATA Cdz7FW7/g0hg0u3fnP7u7L9BvNKjD5/TbX+UW52O5XMA2byU4/6JOoBoxnoUmifnPBJUPNkt76ULmbDKhnzWrZUHuQPDZ7Az4YjA
# DATA VKZRQ0xYucMhToalhRFvnt+iYvm60ICJVIaTsMxDOOn0Ny1gWWiS61OvBA44toZ7ZXisgi4/FZ9QJmie+FCZJExwiojYlQpa8m6J
# DATA UZByvAbSPypQrhCME7XctQWvXN7yHnDpkWAVox1d4mFzgACbFggyY5YA7Tej4TDqY0M+ti3LjptQa4DrW6chpUE/JxLuX1G03MkG
# DATA N8OSfO96WrqWOxXCCVw6X/8Evl7LW17cxb8kEZobcu9X7d13cu4X9u035trFLHPVkMlcPrV+cx0il7kyYkoe5AuGbaVSACQ7mc3F
# DATA Fc4SDD3QqRsFvYgX/uapbjV64ugICywPyAxSmceTHatlbky3xTMbDzyOyCCx/CUKfykY/5JdJS5RjUYTENMGyv+YhnqcYcMaiJJ2
# DATA 1Lnnba8rspLKkso5sCALQpxLpkhBKqhDVABWPtPyLEzKjOqoBRYTHmUPLZiAG5HlMgG2jbDBaWA6DUyngXktGpg7O5idZjIXwMM3
# DATA B+0vg+yvCNg7cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwnjunEMZ04phPHdOKYThzTiWM6cUwn
# DATA junEMZ045jMjjum36iFrbl1SHLMbdp8jcczcyvNOypiW1Futmaks1vOqYu1Chdfld6nxvGRZo9OqttdUOGQ3W/6o0ZiUGw2v1hmJ
# DATA 1JklPFZUI8uEx+orom9VK68FSbWVvFZbm/La67U6zWAlr75Pee20riqvXSuv7c7WvCoxu7V5bfQ6/Gs+r/Va1fPJfq8mr/XOldhA
# DATA u99pBbWVvDaqV2kDjfaV2MCgHQxaq/ba6F6lDTRbV2ID7Van1+6t5LXZeXIbsJKj1Bqt9qhVrx7XWt/vFORxaUDtNy8nYkdjqRax
# DATA k2HZErFrtGjY6OwgYjcYNvMido2wMahmInbNdqvZbhoRu36nH/b6mYhdvdvstP1rF7HDHqqyrG5o79qw9OsstboOY87s/ovp0hWD
# DATA rvVsqbUlQVdOmc+p7BZLbW2Lpeo5YZbo6qqMijXraQYmCmrK1W2uqMMhpoYFJ/lPnX83unDRlGzK64gynBhDI69Op6xmncre5RTj
# DATA ZMVALeKubQIT2ivGCzaKzVktsAWbrlqM05dz+nJOX87pyzl9Oacv5/TlnL6c05dz+nJOX87pyzl9OaMvx+yNSkqOY55U6O/KVz68
# DATA R19v6V9FaI7B5ievvKWO/w3MSUgc1mMlM9Zk64fReI9TZ2U14c9MK5/Q/6b35rhNklU/KAE29Y3FYXS6A5pwe3yCZ03it4qpcDLW
# DATA oyl7BCN35ngQ3UH7zQft3QH7F/iA/UXZD5+Zg/dZYGs7GyKTvPFp1il5KEIWIFge0fdtXIhP95z+c3Zi9Tz2nSxQeR3ciAUWgism
# DATA RizyOJzDinhPCfQwGQLVKvWhlBMz1EIfLBCN4R0M3tEComC9kLXBAov1G7wHNFmHn/bepqsxSO41+6HQRLFEg2JXILuNNYGznChn
# DATA U1fkDah+PlOOc+g9MQg8DZsLH85kWqFYpoush1uZlApdDtFrW/yCWbfvx+TpRuq0umx+1eTb7wegWzQ0/Ul4EiQ4UK8IRU+CsRzN
# DATA D5SBemMUhHUSOIAeBYkQU0jm8+eh5wGTpP5gMUeRzCHoIkf5ah51LRvVhqm0BKvY8ACBTRgevgzCwFCpBymzNChirYDlafi0ejTf
# DATA kr13oHpzgcxhFDEZs4g0tCGBADOlxg8SJWAQj1Olx2jUdDiZ5IF3glGI84vT9lsy+YG8Zk0lvkQn1u1UHEZ2GLmIkQtW5WipHC3V
# DATA ZdDxRjR+bXRV34u4DzBICBTRk2awoRp7YHFX3TAn4k2IA0twh0VwgB6TEDUHlsrt8sD6MTM6mQuZwm2jep5EcL0qQHYHlWCJOkGy
# DATA 1wSY+BKHhPDyczKsnzcZNheyDDfXZ1jyqLJcK2a5ujnPHBqzTRemtccvviWRqf1zqzmvwqy/Z3n21+a5edks64AZ3fDe+pjbOTnO
# DATA EjCZti5Zdb0221aulfnoTDdzed4oiPz6IhoPLI+G0eL51UV+T9ywePdgxkdveAFbz6WMcDKPXnxKRLFDSfFH9FAIPa573jA84ZA2
# DATA B47nJqIKHqw1RPJHCRPVGf8/DY+15pWhAPuhGtf1UAjBtQCy6Ng/y4C84v0NIYUBz3toZLSGWYL9A+wMEtY1rZEpoWwZSLmzUInk
# DATA zQw9MKWjaYbowEXzTVO2FxiE297VgXAHwlcC1Stoy+Fwh8O3wepnhzZWOTvdDTgGhr5gs8BDbod8lemFx5mrUxSlpYzFlF2NITgF
# DATA Xyf2VsHrIPGZUHbCvaogIvrcUARR0kUkMjNyGGQT5+ql1ZOzl3LHBgV+D0ahZxHknQdOP3kX/eQpx1DxhERTN98p4WSZQuDTFuVk
# DATA HVa0gn9QsX32FZSz2rigjORHmyUkdb2KiOS9XOQeIW0yGYjSJiGaqSCYmoRHVGMmPstxWJHEov8MMXdW7LNkkSnfSLdN5xFNmGUF
# DATA gufKFe+NIEmWIGWNp/nweBKwZiOj1nmyVFFiJmXFHshEMoaYeTzVcXI1ebA7abb6o7tItrpk9kCKl99SfFO/mkWRLvBmX+6YATRO
# DATA zUzkibRCM1O+YDO/tbmZdadQzWyC/tmSjOy14BFDN/S7GGIBcgLRZE0IsetVjtSSrBcuAGGK5qUXSTwdxyfjpVBCJ8xsjMEVvsgs
# DATA 9VCb8wY+DJAjMyo+URNuL9qNNWJulLlgO364Rcw4G690jxXpEUWRnITQYiWXMx0oMnBuSa0ElvXTQRTQLHDCAHUYzpfkTxeo40gF
# DATA rwLdk5XcmJnM86ILeddMHy01SzjkfB9iRsoxN46AYYEwEsG1J+6b2wp6Y+166TH4/s5jMBnsnG4Rdd3Qm7L2dvpguTL+am0baVag
# DATA GiGaZpAxCidROmPua+9dHjEDjhKMg+QItNJgZpymWqf+JE5kfJW+IoPrMIBEMsICV9Iv15fq2R9Wv7/zsKp8F+Er0OujqIFyVINA
# DATA K1ibLinr3hguYw0WBYci2sKn40COg6ZU+tbR0RShHpmIaoSJwApTgwN0JrOE+epp1JVm5nxcRd/boWDPxdD65oWGVk3rDmAySIIT
# DATA dBDenTCOhtZCtQqu6TsUeggDbAulygHtveAdG89gRsONpSFPfzGveBzyM2vZantAPwlmqHM+Eqr3U+gI2ZO169YSXqpFb1bA+4ki
# DATA tC9+TDGTwOyH5O2jfpqXwPzy7PPTL07/ePrV2S/p88+gZwnZyj/Sn59Bx/Lsc31xnSzmN6d/oP9/efr12T+w3OXZ37Eo5h9FEpOT
# DATA /h1d+SXrZ37Nypne2S/O/h4Cmme/YHVMSvv0D2f/SEn8gv7+mt5JKeCmn9EPv6ef6Z5/pZd8dfqns185mcznIlCKbWkYrtSwqCyP
# DATA k04PJBbFLqxH04MSfz/CZndEUfuQrFNCLccBR64CM0UwMdfAQxSuP6p4bz2cjQFfaDBFYyHXCtBk7MBb9TPfGJP/kp6I/DkFTTuG
# DATA qseMm1bQXGmU69PQZKM0d2FrIa+pqwjgiuImmXYUm9vv81cPpF2LMUjCrlJAM0olK4geys7GEGd+A+gHLcO5U8/cpe2uQTmTV0l5
# DATA tTyaYKqL1IwBqOFpHvIRtT7smI/1e++FQbpQy7dUYwuIQrG6AlqOxkoTe05ZZ8ibR+NQhawTjpcTQBosxqtymruZ5GakU+xrT0tR
# DATA c7dyOElNhwuuAxdorc3LwIGXYjn1xqDA1SOBnYDAhXDAzcEAsctCLdhym89an7oOHc5C8bnQCFOzdqHJTFF8UzMUZ5VzjCDGWOlx
# DATA 2gdpuLZ46dkw/2UCfPptqAyJ5Wj5yvRBOO8j7r2rHGfm8S3EQJlLM/c/EZwwwL48sEaBoYby60mKfLImhwd44ZvyFg/KKo6Pfp6m
# DATA vI/M4z1cgkV0UJG8Eoor8Sil1skbJThsFZhlNCe96aQ3nfTmtUhv7uRrdpoCXQQ03+QU4DIzgKuaADjpTSe96aQ3nfSmk9500ptO
# DATA etNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfSmk9500ptOetNJbzrpTSe96aQ3nfTmMyO9WW82Bi3/stKbrWF72HmO
# DATA pDcLi887iW9S6hG5Ra8vNGNdrsv+UtQNu1nF+g3hoeJf/FZev7A7GIad1VqGJqBfH9X85mfljteseX7Nq1W7/KfeLHcaHuHjcrde
# DATA bpbb3XLNb3l+t9z2vVqbvtTzjdHqdJrdUN6Rz7Pf8LM80/uyPLf8LMuiLGoZRrPeClelLNtdr9ZsjzqdcblWpey1P+tSZlv1sk8/
# DATA tDrlWq1TbpebzXKt0S1YSy3sh7WC5mGvFQwDf53mYWNdURqS+77KcdsSYWxYRcnb+KDT7/fWKDLWOl7d73zWaZUbVJJ616tSmTpe
# DATA za9+Vqa2qDeohDWvIK0YhO1Ga23emp12ljdK2KrmrmUZ1bxaZK3Rb7QuodTIXU8rNUovtpQaKS/97i5KjbkrUGr0w044sJQag9ag
# DATA PciUGtsDfxBYSo21Zr9Tv3alRuxtL2+DNORwrRiXYGPzkEYytighSjmsFWbEjc63PfxLUMNjuJElof2ttcQovzKc3DHq71v5WzuX
# DATA 4BRBKGzH/Ku4m+cgGpoeWgA8FwpV7X4xYUUJf2WikIU6aVKd0L91+Te3WtVoGtnIdvPbaxUeBSxSmWXOly2XWgtY6yUcN0o1nmsM
# DATA Gk+utwKpFN9uvp3TKTQNz2ILkyGnA+l0IJ0OpNOBdDqQTgfS6UA6HUinA+l0IJ0OpNOBdDqQwwCd+06tLHqKsukY4o+EZrTk4319
# DATA 3v0kVPFMlnvcU3KRuIAnJCmY6tvY6LdXY0nG/kS0H3OJqLmqlYpcOT8ZIZEFebI6Ti9H7b1ZFPZDfRoRZ+QQP+yhPfI6kNnJG3c6
# DATA 3J0O3/l0ePGIljso7g6Kb+fdfmYOkN+PHkoXKpF/mi6x5B/JIUtb+MYcebRIU9FlxnKoE88+WD31jKOgPPKqs9NDpCInM9NgHF6Q
# DATA PtuwWkrokbs43RxPEBq1z3k75uxdmLN5RwmbIj5svg/jJW77Ef3dwplNTnEu8ocfyMfngS/b1MEFSSJf30wSqWpTCCJfxynOIY51
# DATA wyllfJDYLOMRcidTwXlwnM6HLitNeZYg8BxHQznBHM9ZBSJl14QQFJLxhiHZ0RiAiCYssRw85pJoRZQn4c68bJW8sWOVvKU5Qckn
# DATA 6wp5PRiDV4C5ejm71Jn4gjlzLUs4TCvqDRFdpqdRU7xAwvM6aM6Ra8Yf6oKE/iI5mY/EpldRMbofXLBefrS5XqRHKUtZDBiZZDYy
# DATA DRKak3pTmtN6GGdYGBTUrViQAM1AJv4DRMMmFU5FoQyEBCnriNDnGcb746UGN0/RRv7rjjbyQbxgDoufLI6y+tBs0zPNPh1Phtg0
# DATA ApkGGgRmmF6hQ7CakZIxGhDUIGfWp4obj+IFTrxVvI8wIWBuBWZKEFx3NA5+aog6npB9NhsKL1g/H2zhntWDqtQQza+9mb4kNfRB
# DATA Eh/DBqjMNLs5Co10LG+SI6MJFn2wcNybeospiqtHGBAEsyAqZJnGYN4HVTQvLj/FfvPhjv2GjVoxt1iStczIMIkXYB9fgKliLOAh
# DATA 4TOyiPdDFWsw0CMLmJYjGUoZltlEvIGYC43Xxfq4WSrbl4WhIYPZbhLuJuE7T8LdjPsFn3FvnEw/05RtvI/F7GgRVVbe1XL3NnXo
# DATA Ygvr/ZcortlW15GtlNbmULkQjPlbkf5sZV+kGEw/xs4hedly2tc5USeN7/5gZVulnuSvsstZj/EXLk3Ov49zyl4Qn2CtF2YcG5B5
# DATA 0gRexxeyh/joNLubZ5S37nmic9qR2NYzW6rEfHPAwWyg2gLU/vM3/6RhBL9y5AuVnSBIbx6Oxzx1UUITwuj1PeDP1DsSlBXMWS1i
# DATA ABY2mrGMFpOebq7AS0bL+Wii0CwDVp4bHEXysyA/JiPDtBmkZhbnl8d7HkHSpaiRS1RbSZgRzhk2QL0CLTJDmXTFSZCscOrmG5RF
# DATA jQxwZMWql5BWy0rGoTaH2nZGbSv25tZO3NrJJRDbRnB4neS7LNA0VDz6TOaOuuaF+BwH79MnhN8GBHDOz7PXWlaWTgQrMrYc5K7l
# DATA 1jRkqZ8uv03jL5/95iveXn9yntC9ftQMZ+aCWWGQAyJFyfhaXujeloyvVmqb11/UhgI7s3Jpl9yah012sysmv92rzK7aeEG/v6f5
# DATA f+fxPGcSe98+L9smEZPt7Mo51Vy18l3fmm0FX82CmexK5VUuMfmQt3iYrpBaElGwsLu35UywyrPanmwH1bJLMv5EIlU1I9+tQOwt
# DATA SeIJxZ8EW7GUVjYE2KzUP0zN/hJ0PgNu35NgqmFqZsnhk1E0DrNxIgJb7Rx7dRKmvDUrHdSbw4y8memB1QonIK5sXJGtbwR1Cyag
# DATA d1p5AyXVZ0YDzR2MIdUae6hUiwndj+3BWTrMJ90PpuAOnlEBIpxTDJIZL/Ry5BhS5AhXnoxCAfDZwIWSgWiaxzVe2CLQUfGUmB1K
# DATA aIim08WMhh7FH5wnl77F9f6yoGdLhIvn6DyHsHW4fsMaXF+e/Vz0rqCc9c3pvyppLohzQYvri1UFrn+h276CQJdIa53+m5UOfWKB
# DATA rT/QPVpk609nvzr930al6/QLuvErftfvzv4bK3ThpIN3+tvTL0//jYwmGDvBrecC/zO4t7ZuQCowiSHvOsE4wfZmcAwrtaagJ6ch
# DATA idn7aGScCuv3CfOGy9KFpt0uKd3QI3T2UdDDOCWzdWHDZpsB2XkvxAxhm9jWx3SXyZCT2spB/2xkuGm1rUKrXJ/Wlqh9G/0n3pJt
# DATA vdW68ycpNbe+MW9gVymxFYiwlRZXUAuEUhgnr3VOc125tNYHAYFO/Ey5blZL1WqVvQZVAA1RFe8DciAG9bCCBU+6RsEMa8F65/88
# DATA 6B0ikyJHnRoRCjRX+JAcAc4WFDW0zjW3zTAl33melnjWuQVwulnOvV+1e9eaWRf36i9HMO8GPfpVO/Sd/PnO7vxGvLlYY67odozu
# DATA WepD16GRlSs4S/ykSrPdLiZNuoNULZoNsGjWAzIPsJO4RAWNIOlDnSaiIowjaElNB/q1wyAaI17ZD6BVxNpC+WLB2wamoifk4PQC
# DATA czRNZygSQqTUQ3ZVy8pSZs6AVN5H+WeVJt6KPiKbQ3iFLvKZcj5tzvGNKVb4eA67YIWoWSAB2HjAklkCC1JzVpxKdH9J4O0hImXR
# DATA IFAn2UMBhmGKfYhROsI6ZoCoRl90V1CuaIgNiP1ROAk83vnOKlwz9kVOSstJaTkprWuU0jrXB+001dkRPt/cLOAyk4ArmAM46Swn
# DATA neWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x0lpPOctJZTjrLSWc56SwnneWks5x01jMjneU3
# DATA GtXmpaWzGsP2sP0cSWflVp13Es7iiuW8dLniRJqpWsvRUbRqnXyF17vdzTVerXcbq0JOXZ8lqVRSlrhUu9rpdnvrxKXqkkg/SpiC
# DATA Sr2sZWlL1TmffGCuk1eTGnTr7da655vNnZ7v9rqt3rrnO41dnu+EvXZQK1bCxG/UPd9vlcmwm102b39SrzXLNb/m8bWyXCvXavVy
# DATA rdEut9terVOzk+YNowV5rs6gM+iuq0GWCytYfrvrNeo1Mni82quOutVCcqbuVpLrXkICi7uQlsCS3mhJYNVbrV7bv4wEVjXshoEl
# DATA geVTQu1MAssfVAeNTALL77Rqre71S2DRTKhMv+80afd98pX5uFXO04jH0yl6fEDO6D5pDKfApy6wTiDRoZV1iXiL8aNCyMTyASt3
# DATA BwXYb6B4R0Hx7AHttYvzwHVzPh0l7HCUUFYHESdcs9jWyhcivxAgc0TPnvgoIJc9YdzgmhW7ogzX2oiPNtR8hGGTaJcJHqvsIG5s
# DATA Tb/4+zn1lH9RC8XhuGJu68nm542fPuc1G6Zwm2W9jIHvJMe1zXg3T+sLxrzOJhfjcyeXnAWn8+V0vpzOl9P5cjpfTufL6Xw5nS+n
# DATA 8+V0vpzOl9P5esl0vmAL6oR8ODi0Vb/mWDLlikDp7oitx4ukH8JA2KoOoyGDTNUx7zarADzzEcQK3kqSGHl8UyEvdC+CPDRGJ0cy
# DATA JpvX3imAaWtOwBC2hMlFSdS/sK2R22FfNMdMIvSdhopPXmFcI/Dcezs7+k84epmuGQv2Dx8zRn+U5QZbLYfRlKpDqZoxjajifTi2
# DATA kn8Dgw91V4RUSzjHOAnkDBW3Ot7awx5lml/yi6z8KUJdGmpwEur92OBT7wRnFhX6pN84g2TWXPs4tVPWP9Ivr23DHdyG1D5Zue5k
# DATA Jdt/lMuMkFGZPGiSRvUmnAZEPgT1Hz42YP6TV0ziFeSN3mouvEpjFVTY6Br19uwY5C25UdcGnz0qllcV1xjb1v7C5VzXeLslQ5M5
# DATA vJ4SYrwsdbYnGLo/T8Y05fvbv5Wv2AxIX/e/8x35To9SnX7yylss8fDK/qMNyFuBbhoK0/l9Rux70qiO4t6xKVyKTcGxKLzYLAoX
# DATA Zbd/quwKJgArJRKyPovJfR7A3O6+r2m4uaR8kHUBastoc0He1Gf3M+YBySUe2vbgfe63vM0Li0Ibn8pVh4AFq+9lT91CTjUPIR+N
# DATA 3Uhwb5SYFBUC9ert5PbPHNnEc3C4mv97xcoJeVKMq9ZNKHKNrFVNuChL1sdJpKBbNGWtRsJuADOGJcvwgDBzWQoEfAIis8lCOByW
# DATA HKcuGQJ9MUZlPGwo8JKpMNpbnB7gOAgY0cfDOYsrJSGH0VmBSwluMdD3eGGQ+can4UOO8SpmjXN1jF6Mc/ImBQfuHLjbCdwVmHIc
# DATA Z5bjzLoAqtsIHa+LS+sdIWwiw1ZzeRVEYDPPlH1umrHxJkjuVWRBV64u+m29E0MzjuvbwJoukTJc5mBZjmCdKnI85og2CyBgrZi9
# DATA 23cQYjrEmCafDtQFhajlW0n+cFhc3fbjWskv1T8lp6hztIFSXgXV6F3v8Cc22bwEsbnFjK3ZQysKwD5LNpzEHm8l2SI83BDgDd3D
# DATA wp0rQsEbyeRNDCszneeXRx5THqGXUhhpHcXZwhCczaTXlBSF2X8NjoP7MsQqNjMorOgwKLqJqgfmezuZ5rnQhDUrgEiLHZJT/Fjk
# DATA MEF6JhJJ46UKhJruDoYrIeCip09wuotdJ3NOWeG/imeaCx6RMPKiP18oFaZxNMFF3mgEwiqQxLHaBbi7Up2VgiFkUxEbJmdTC2mt
# DATA fOgUc0u9wm9Ch2rOZyznfNr5FwOhZm7GQVQHUXeCqDYWcQDVAdStwPNpk72+n+skUzi6eTTJRJnuyzIpE6CWLBVAKZ33lqZBBMEi
# DATA ju9wddHv6CqDmH01eDmZLTQ4onxhy9l0afggd2Rw5eya3IgSFFkBCB0FEFBnpX4fMr8lBo810Tp14ngNUpU9CjAw/qTUgRSS0T9m
# DATA 4MpcYeoJSM6HnI7Kney5McPSZq0is/GBRX/kcx5XWneYIdF+agUyYucAvCMGRrkv2oYw0SN1LHnzXRaPrcg4mq9bUg7T6IjL/iZ/
# DATA 2oJd89rgspPABixKzXwTbMy1MXZXS2e9hAC7ro0LCrA/erxZgV0qVhTYMYkLtUa6CtovtRL7R9gySiVPFqls92ILnDJ3qiLSxRwI
# DATA ypx6BTrCJowAGyi83oKArmJMjfoV782ICVYXTLTrTaKUZ4+y1wXblVhFlDeByDXurbwyLEoMkCCi1yVKn+2Jpe0LFnTBCv7Pf/jD
# DATA 5hrOWaNUNFO6JqEQ/yKuGvWjuZG8518y9SXmviVQLVyq8Uyfup+TtSXM44vDq/NI8Pm9IR8Kp7nBpBcdLaD7qEK/JT3ciVSUqD8G
# DATA BPaZwjca8G8yYb+KGr2krU7S3Wz1/WAipgAq66zqxFowxQGDrezzFVZb8FSPwzkksWR3k3naYxkPjF4s9LGEtKyodU3BDIgOQeiP
# DATA skOjJzWF2qBgOsjTN7+/vpDxidYZ555K8dkiXIS6/t7FDA6TNppAZ0zMJ0HEwRy+oI6bhxCAflM6JK9JiOGkmaFywqj6IY4WcH1S
# DATA BU4RQuKE5vIUZHpDqCiSq0SjXYnpmaH9ghX5zhbbU05C6rC4QunNk+CY/OYJlUFX5ofqKMFIEWQHYpYJYZhwkCpQQKPcdM7CcUgL
# DATA uETmJ9SRp2ZkUKPqhEaNlOeSESgerWXVTFxuHik695Dmv5qFG9jvqdbrR7vW60eswGctV+F8Y9a71XJYEh5hP7gcEKGCpMplwNtk
# DATA 7PWG8jzlWEWGDMPhkGvYHgeCXsrk1TRD4/CO3KPMGaOpoL4Ig+1PZDdroULzIEH2LNogwVyR6iFcq3cX6okdB1vUrj8aiPqjGPxZ
# DATA AeKl1JK6IV6KhTdbRo9aIrQV9P759Juzvzv98vR/n/7p7NfQvTv7GSTx6L/fnP727Fcijfe70y/OPj/9Cn9P/3T61dmvVxX17HRY
# DATA K+9nrMaHZ785+yWeOv2aLrLenkjv0d8/enTLl2f/QM/9+eznkNNDDnpJeFI20ntfn/2C/v4aP7Pi3h+dtN7zEK0RS7P15mXK+SBC
# DATA L53KtmAoNvzQxGaE+R5wjBDDAEw/jBRkfQO/P9DbSZKwH80U5koXGI+4t09iJuvfqqT3huTL6kBOTM+O0qB2blpHb7VNrk9KT0wn
# DATA W0n8UExJKE+KN2MkstYcw5NrUcvmHdUzdeiCqkImjHjbJJwunJ7eDm125ZJ6Aut5LOehB1FmiZv1CEDo0U3wPA9jH2XDEplrfKJE
# DATA fbTCOfOsifQvHzpAo0WTCc7oQEyIGtuIEV/I/rbIABc71dOS2Du/EE5jz/n5J/TzWlLvUu79JVmAuRHXfg2efSfHfhG/fjNuXUyy
# DATA WAOWtN7T7DrXoaRXLKpeFJGQasB0kwWPmNouEflf8YklEcWSxVlZYxUmi+NwHs/4mTDlA+0xwaX5KB6ku8jkfYg6lGWsYo6oehEh
# DATA 4I27VPxJhA0mMaEy7NkSR5+ZC70zSBcJhMECJhilSuZ4fkmH7ZMQ/YdLtOSWER4cUQJEYIWV6rQxpMFY5L76CFZrPTOnhufU8Jwa
# DATA 3jWq4e3iPXaaq+wKdm8Ut18Gtl8FaneqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8p4rnVPGcKp5TxXOqeE4Vz6niOVU8
# DATA p4rnVPGcKp5TxXOqeE4Vz6niOVW8Z0YVr9nye/X2ZVXxhsNuOHiOVPGKK887CePlVN/qXUs1rl6tG9W3Wrud140b9jtdVTeUwYg8
# DATA q0miniXRaFSztvFFbU8OT/ndXHrtht+v91caym/WPN/3R367elxrND4rt7xurVyrN72uT3+q5Q6+lLv+mpZbleZr+pRaszpqtD5r
# DATA t712rdwgO6g1zlGdM4mtyMT57bUV0LGU+yjzlnHWm1kF1HPv/Vaj77fq1ZUs11tVr9asfVamsjbIWsrt2qTZoLx/Vva7+sqlC1Dz
# DATA LyF0x71CC91JB7OE7tqNer3R2EHobjBs5YXugkG338iE7tqtZrfVNEJ3g3a/2rOE7tq1eq3RvgGhO3Sp8na84bF7sW4t6sN9L6RR
# DATA IApKknBhMW9FKq7OC2bZclk+aYVbVoJUuoZWApGFeL+d1roI/IWcqsextyoDJ/WMWgJbW3QTVl3NpIHleQk5lbZI163fKlBUtFuV
# DATA WVtbM8bx6dWv6jY1uB2s4LqgiJN2c9JuTtrNSbs5aTcn7eak3Zy0m5N2c9JuTtrNSbu9ZNJutpibFJsPbN0RIbUBTrm9sv9d+cZL
# DATA jizLpSTP4nkwlvvRo159L5iPKjyT/P/Ze9smN44r39Ov9SlqZsLBbhMAUQAKD6KauhStpxlJ5iVpa+9aWkcBKDRKBFAQCuhmW1aE
# DATA bN+5MxPjWEfsTsRG3Li7Exu7EftmX2js0bUsW5oX+wW6v8J8kj3/czKzsvDUQD+TTNkkgUJVVj7nyZOZ/98OX9y9TTmA46j0HuVE
# DATA G0NjZjbm23dy77gj3+jHlHuRafIWtuPt+HYoH8phMiuQ+XfOBcPPLhw50wQxmQKaIx3uELU7RL3sEPXcMR93nNodp972OPUa4dvL
# DATA OmYtrYDtYOi1yyqrOWZ9jUIeV0Fd6Krj2apm4Ku3s7+rJG11sxuxAyMTgFdPZX2T+p4xC/IshmHMAnSBwjaw718WnbDFgteiSv5q
# DATA 4VsZTyHFbIY1FAMOVUv+nxJd/byJr7lgIuzXl0W4aUW4snl8eVAFpY3jwdGkK6dEUj2U6faq7zkOxEIMfSuGTTuC+eit5D08UC0q
# DATA MqJBzy/u4QFbeTyMMcALkxN9IPndHlQ20YfwMfyUBzq0vZTMknGBfZrUSgfw+g+OPChpopLF4OWJUSTeeqFzSa3jc+PUDFWIXQqC
# DATA AoSZ09cBdhIYPSokfRyc+RNck6N0inV3nlKxBNOQLWJLBACnwVmBkZdRuzhJ5snazV1bDAAmG3q/NBlGuiN6j2YvB5gh9RmAwe27
# DATA g93BKkGIdtbXnA5oeHEOFjtIrLNk11uyzm59we3WbaGw1y4PxAvm1kLwotE3yEkCMvUnZdFtxT9o8zFSmCJrGarXrir0nChwXAY2
# DATA dUEB6aLJqUvUpJbDUzdTQpyrf8hqm6bAItJvTJBWNayzanumIM17evREaJYKnErzU9kWizDP6h7lJF1CDxslZkNln6GC0Yc0UoYS
# DATA ApOalDdQFDr5Lb7BGCXzEtwc50cs9ipRjiiLdYzfNRO1mOeAFFXRM5rGkwIrs3NstCp7zkLTivc2PoANUgRFVgCOYKyJ9kMszK2P
# DATA 9WNAV1SseZtS1NURf1NLXHVpdovYUBI49wo85St4R9gsK6pO6DGmyX4EFauSZxnVCSuLDj0GFSjqy6ro6hcuxvglErCx+yRnaTpL
# DATA c5mlmRunnMfUeUxPM1CvX5hSYpAqZcVJkgxZpY4bRCZPORhIU1kqklhS9bwgzoqCDEbQnUMzwvo0U8HYs+LJ6p1qV7yMuB0F7C22
# DATA EpS6o7RJtdzIYaLnGzN2Ey7gcIANDCKQ7aBgm0DBxOKyTatVdxo/N9Nd9JfV92uVTs5V9Xn13VrGM29+3HyMWJZ/W3Jc/Ff9+mqU
# DATA iy4MQbn8aBRRZzJm12IRRxa1ZYj1DT/w9u2VjEqtTBeUG/HDSBHIaAqCrXKDowLZ7dj726Z60cPXKcZLhIw9JCnWPORUR8o9BIyt
# DATA wzDti5aqttDp0mCQXgQH50ry78lhwvnXpXFqnM+9ajmfe7WmlXuPeaEGyea+VmUSFEsBdJ6yHKVIY8pd4hceRMAXYbOupw7hilDp
# DATA BeRWrg1un2HB6gyzGrTk2dvUp1Ls3prwVHYsE5gs3ypzta7aCKx8m8KU4mUyNpzi0WyKIQeipYP8xIpHDIb1UM2j2ZWi4JlJ2AF2
# DATA NA5uQN7Vt8i7B6gCE5GVyNYHc9k3V+2qlfJc9hV4Ks0m6r4URUrzVFFKBbFPWiP2o3cn4SG28uqlAdabzZYGzpNndh++ZZa9vzq/
# DATA stFAIfySp6G2rnUmvcWcCuFGAN0n9MIDsjmMmU4W7lNqeAOFduqy6vAw6TLJz+tjHdh7JELBzLTCFbN8YlZlUhroKddZkxct+iKy
# DATA zR7Mtq5pldUZlw2MknHGMZA30HQePsZV5XUZeX6TalhX51XoVeu8Z4gqKrYFsguBpkvKESO2G2Pkua4l3v4sVnwv5sYq7w2bjbzl
# DATA /KYivF4Uh0SG8erFU0jM2hyv//v465NfHX97/BUYW197x/96/Lvjr4//+/FXjN76ahHY9b/TT/9y/B0YWyd/j1s8QXId/9vxn+in
# DATA b05+efKPBYRDYVJY39Jvf/RO/g4/FemOr+n3X/Gbvj7+lt781ckXjAcDsksRwH5FX/9IAdJPjtn1PLhUMqgfusyhzQOSPiSN4QOl
# DATA JqlxgZNZZ8rq99KhUIZFU4EvHmD6Fw/FBSntFi7UHk6fgwMAhRJ+ChxG3ojK2z07SiM/CQdrMV5vYmW8Gx6ZmDqOl+1rUR3EVYO8
# DATA lpTK5ZG8VC3Mloweq2o5iCmek6P5+6U26pvfzVXSi4R5wWWoYiJa+LIzP9LxckCvzYruwplej6MMdJCxICaApOouy1A5uOS8FL0N
# DATA 9gKJjDBDFcwpYnh+jvC15L0Td/XsmHo3mV6Lc0qldIHsdXplXG3PLLay60J7nZ4Kh/Zy5sDFmwOa9nU2K+ClWG25KgvgMgyAjcb/
# DATA LYf/qxn9pWIu5IIF/bphjeoyOGALyQfUFGtDKXPe16eswDUQqlechPl0vjtVWyN4CwSLhMThxLxJB8UplwUnFKdyHWxEBnvCvl74
# DATA g7ABJ4XrLZqEg4Ky5GhAi7szFF/U5WKEsTahGsJryN0M88QR1qaA2TEC84ACFZcHnFPUxuGaiUdFymIGsXtkXUzjUaQdVbx8htCx
# DATA DA2zpSA2C71Y7BADgnKUMEcJc5Swy6OEbTjkbDQH2tR0vtppwFlmARcxCXCkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOk
# DATA MEcKc6QwRwpzpDBHCnOkMEcKc6QwRwpzpDBHCnOkMEcKc6QwRwq7MaSwWrva5Z/PRApr9IJe+zkihS0sPW+ECrPzxQ+8qt/sB/XW
# DATA HG2qTr1jM1pGm6o2JYe4jKQMaqxIKaQs388p9cyXXcW3C6+ey3/zzlzoQcu/xNBb9SzwWisXuKQqC9yv1m0IWC7wVq/ZbvfmA68H
# DATA rQsPPQd6qwmLTSBlfj0DvQXNXABREIbN6kKzoMc9328e1IJBpen5jVMIZKvrROMMADJubBpAJu02ByALwlZ9AwBZ7goAZEG30ytn
# DATA ALJ6J4iaZQMg6/Q6lW5kAciCWqfVunQAmW6ga+FTJT/QFLLc/WZ01AsEwSa0sXwQmjeW9eM6pxYcmdajbSzKLHlm02WBUl1ZIBXb
# DATA 8VApLVkT9tkgyr0551EQywDP8fzFeJP8gOwEmFRLPJIV45GUTJlfZlmy0BcsvKByV8+1qPf2M7tkLvpNtueWcdFarVaehoZV5tWU
# DATA sly5FebKYo21k79xzvdg3IcOQ+YwZA5D5jBkDkPmMGQOQ+YwZA5D5jBkDkPmMGQvGYYMdYFC6Q6iQsTLRN29coGd7vxpTGZ3lO79
# DATA 9OMCHKoH0R5bsAV0tA/x0x6q5F1Tofl0Gayjyc7uZ3FvRx7a/UwHTS0UJkg46kSlEVmou0X1qrt28HdZ1Vkf3NiR6O3eRVfw0a0n
# DATA 2TG2ruDEPrfmONhHqN8vpYhjH2vei/TTU5RUVvKgifFkR/VW0CeW9FMCRt3be2O1ez/9AQy7u5Q+BP4a/bb7GT+9N77LZzIoTvTj
# DATA X/A1isfS1OQSbLL+rsnwu1LrMKHnRp/VMMrzt5S+M+W9QsLpkz9G+dl7gkNS+fOXE4o+EzwoP+JEsk9s+bufr34dk946UTzY2aGk
# DATA FpHm3Tts2gLyprKEYkJJNvWCGhKnvsRu3N3PsgpjXZa42/dRxtlcvKwGqVgiVyWH1Fiw+1mWYSg6FGdM2Ri/psh5LOmGdMa3b+ub
# DATA S+MZmSafqZi/KnfilB3dV+CI0MT6Q5y6+/cv/kmdaQQ2L77t71IXQ5FYCL7o764JG8cj7bAf4bgkL38shv55Vhc+V3WEJ5O6TS5W
# DATA ZfXA3Vztvyv1bA8zWF31rBsKlaCcb1GT2UikhIXQx9WBWxldeH2dgZu1efXUBGdIT3uKy9fuLqyan+XAXD+zrkk8gspq1h5UohAV
# DATA nSQzB1wSLT6DEg9oPmT6VF0DzWMyVuzmIk3BHsYjmi4uCxQrafRQNJdJjhnjdCbOqDPh9CVefH2JbUkyN0F3gldWcv769TiZ93EI
# DATA HkQOiK/qg9PhPl41TYbJhGZma5kyN1G04vk5wn0ZpJlFjY2LRs0sEzE5I2vGyy0RSZXmFbZ7fllLAwtm08iJ0cvULRDwlHqSiXzY
# DATA Qu9PySoriOtJtOwReWN5y2peMsYsEnA9YT30Z5MpS33F6r1jGvlHop+QKKkPI2K/RujjNOXRF+iIfq7hOBPKmVAbmlBz/asT7XKi
# DATA Xdbwu9L4ugliXm/MYjC18rJVRsrrbdGFspsSRp5xlKChHfaT3AglCAE9gJW8+xCxQdGxpk4oc2EFH4ueUnMMB3EPijcQ3YbzQSSk
# DATA RlHU1ZixbfkpJqIK+KDktCGtXliipOXgKZvAU4aJFB3r3avP64AoE3ajiQS+fF59N3b7CDf7AX9afac2dxRfiD8/D+gUO/e2VMlv
# DATA wnBcrZOflUWOZcFePS2Oz7OibGTD+DVJZvv9rDF8wrB3lvDQuKTZiIxH1qLKNkyjPR8kMWtbddg89PQJeliNMxabG7N8L4xNisN+
# DATA NL0IysA58i/YLv9+GKVPPXa2W2gBaOMquJNJL0vGiSs8ZZ6hbTochoOnlFdaPpDDw22zATDdjGr0ohGXAYu34RSE151NtLguDVIX
# DATA w7TImuG2cIbK+nzLWrXk2xs0xsu+P2bqzGJT+5RtRXUuilYKGWL1aASWheQlS9PJYkKq6F1ROi15f8NAjKjTH8WfziKjoEiVlCZ0
# DATA YCVM+5h29EOuicjXqaq4F5CbWTe1bV6eUgd1ryc5+SHVHVZB1FLNBkNqMonSyFWILVSFGjVIeLJwO08hBTlnyqrcC1l2USH/BpGa
# DATA ZHK2Kw05I+rdyw/D19WC69u14DfCAdsRaqoQ2SwaGAecIelsjAkYJTCctI/U3KAjOouy07nk8UoNcpflyCeK7Ua51osiiChiqkUW
# DATA RZSOo07MRFhRv5wcsZ6hmYSPosOLyEF77Nu2ApbXZ2E2lCrYCirXxFzUFFyadg25a0Nnr0g9ZhrWCUHloYw6JAMbpjp2UHh9sghR
# DATA v5BlrALKwodUqaEDeYCtYmqPzY2FqrxAro0sCOfXcH6NDf0a+Zrm3BrOrXHGNaGVLpBL0yhXVTZHf4UpTtXceDeunZWxzrvBTMaV
# DATA HHve6M3LHNj9rU4u6mtm0su7GuyR01zRs17Opex8JHaG0Lek1xPTIOyKXZBzSPCuFvqZbSTT6+yo7Sm7yi+iW/iIN/TjFRIp9bTp
# DATA GfV3M8+vyvFNDAMTMu7JeOEzd7g4DJ/JHWU5JxeN+Wjeat8Jb5LhlFhlunFU1dMmqvq7iWrl1Kj6zY2jKtt+EFn+dFrc9O1Z7MwV
# DATA E7/asuj5VvQqa2KnVgWNP0vOBfD0D7y9O7xPcUgmttzI5sdkeO81kVbIshDHQuw6mF3K1bkxDe5TOY57R4LIKrLxzVjtw1xa4cAR
# DATA k4gmg13L1M4p/P8nsk07eoJKE/MeRkkD0pEpw2FIwztgO2N6lAw0zMAUFSibxWogpaITqsmWUFLN3l8LaYkhORkUGWbJO7boLV3w
# DATA MBOhicKLUvC68c9/HmNIYffKaJZCkD89Its3GaaZF9WOWT8ajE9ZOJ4r1Wzx2ParZsvAkv+yZ4sef4gPWYmfKTDZyiWNMppa1Uds
# DATA WC6xl8Mqt1iHswnZxGTS2bTD/8bwwq9AG8wzCE9+g78XaYf/9fhL5hH+6fi74997J//55NfH3x5/c/Jf6Mnv6JPiFjLjEMRCCZxD
# DATA 9hiI+CUwiidf0A2/O/kHeugb3Pbd8b9SOPrJ3x9/B1zi14xBpCAd8/B5mGGY6pVNLLjCg3iCHKVnCspfyR2ORmKwcJKhO0uEySJ6
# DATA SKUoNAIYVobgQT2pNnrGcdSh2fg6uOEjvY2BBgBGqzm0oTWZ0AV21XDDhVK5PLShqiP6NnA2NHGHf1m4H9tXrA73cdJTe1ouHG3I
# DATA EciBDeOUK7vDGm5WbBeONXzz2XiAXibUzpBh0p0NQpDXkylr9pS8D9H3c9+V7fPixS9sjKdnzf4nisNsyD1lKtug4EJJpqFeywpH
# DATA go5ZABqeXgVXWy3zLeu6cIanp8HhDN1If46RXnMLzzLAvxyewisb3C9+bN9oaN9yZL+agV2q5VweWMzC62o5lwEnnEslVgBAAlKc
# DATA v7hjJVafc5xPUCguTQWVA21Nb6JOUTy8+Vq2FWuJblhJI/aKzufbhkRC42XNYpdOkw6vOPJ4rFFxzI/jWtKlufYoNdGPZpPEC4eM
# DATA f+MhPyKzIe7EWBrP2QQ5CyB6hoPFCLwbwRuldlSrtUKyHqg434/CFBFi264zhStGjET26gilTtbWVVG3Z0dSvxyt0NEKHa3wsmiF
# DATA Gw41G01tNrWMr9LGP4uJfxEWvmMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFjFTpWoWMVOlahYxU6VqFj
# DATA FTpWoWMVOlahYxU6VuGNYRUGfq0WdM7IKoy6PT9qPEeswrmF561JhYHvVf3yQbHV+tRvFKsNrxHQ3/1qUPm01vIqXr3iVRsHrVYu
# DATA lzp+u9rpzWPsKKz6UoxdbYFsKCf9BODXygP8gqo/R/CrNbOylmNrGcEvakZhZxGcaPEBm0Eu+Eq1lQ++VV0ZuklmLvRaOVgTenCm
# DATA 0O0SafperdY4qLWG1LUWa62DWmvjnPYXYYQN3wv8Rr8eBHOhdIJOu91ZiqLcHjso7UZjB6UJWtjBejdoNrqnYgfDXrtXz2EHu/R3
# DATA t2JhB7v1oBEY7GC706m1axZ2sBLUmtVLxw6abWoQ/t/faL6+htsn9q23YBdpc3zubWagVFOvtyPqbuKwIPFbCjAM1EpcZYHWh4XF
# DATA hRfMud1to1EXSH7eTeae58MO8Oryxw6TrdONcyjQphMyRYzcfFD3wnlDxcIG5iNrby7QI7pa9iov8/bKYko+aRX4Pvkv9ceeca8n
# DATA Ds5la2E+T9aYLWuTzPaEAw464KADDjrgoAMOOuCgAw464KADDjrgoAMOOuDgSwYctPlukmzxYggpjY+KI/q7P2iWb1fKBZpZqp8O
# DATA uQh3ZcqmMV9vyiEZPuiGRnabfwWXrjNEwJH3//1vXquMb90oGpc+ov9GoK1RuPf2yq9/dOtD1lLnc3S8UINA6EcJosRTHoqwhGUO
# DATA 3yAuXvsI9zIdL2ynCHHXPIVP/K537aNskjovSqfwI0evev/+q/8XkVlI+061Ur4tV1ncE10DgtQoM4cQc2e7Tzvb7c50v+hnurcl
# DATA hd2Es95zLrb1mLD30DTMEyXvfVR7W9tlKRzsWk+HPz9HIy+DAjZ/mP2iGWCLkgBnJYDl/bX6rP57TO2SiiCv6UVG1+aHcD2GXjeh
# DATA H9JDPqP9EE5IVC2WAuqH8aTkPY6n7H7Sgu9SAUW4fDaW48mqcHPH98NMymgM0cakx2eRM9GcOYWbhXJ+GsFUDo3cDmyiq1e6uaZT
# DATA sFYLcsaQM4bmjaGFHtWJ3jjRm9PMqJshhvNQ6isTLbqJwV98krSNIs4jo91AzTDeHynyl9JQU/jICQ0LHYhb9HCzKEmkIfCrcI9q
# DATA PA5vyGf5DtGhgRtyYGu3LNFM2Rj89QSqM/CPZUo2Ng+GfRei2uFwX5vhvigp0CdRSZ9yq1kN+2K3o8hC88fV9/L2XO5ZnvCn5wHe
# DATA ZeXFltyVx2v4STpXhbjyAK2CSldsKwGuPDlMRKwpmUEwJoQci0BWhmgpWiIRNTxkL5TIMol5SOPaAbzIP4c8y2SYVy8SlSKy/ZJs
# DATA vAshCEO1IxSN+h4byvrMqTQaNTtYLuy8KABtFt7EJskSaHJMSzlgbMCCMmcMPWAJQp+Pf3Xmknu0cck9kgPmYqXronsPtgg6wpDZ
# DATA AFQc+0r9O2XSVzRmdRzFEsqjw1B8LOkjat9UBDJJva/5jPAYqn1R3JsOoqkCC0xUXNJxMj1/keVSdnVllvUmW5bZj9bRylS/JGX2
# DATA IwgQIR/bCUXIBkSxNJFeR9GCZvvCyKLcpU4cF5MeWSOGp9WLDkVzSg9uU5GEx52yuMMlfcj0N2aumEbHpd+epUfnL618mp6D4vpg
# DATA 4+L6IAS4nRczqK/PeFRpX7T0TWOgXm8f/vCn0ZFY++0QClpePxlKw8LkYMShsUbdyKOCmoAWBlQOeFXsgO/FzwQfx9CErDDnhd/O
# DATA X2j5lF1ZoWWj8JZl9mR1menxXPWKohyIa1l5iT8C+/AxDFATSoUVOBBHDMsjd9Q4wd447z6Xb4/xXdQJQYQM455Ynjg25Y1nfHiO
# DATA xRNGQLtcQL+Xxf3ml0hl0xL5IFLKdRg+puonRbiU80GRHmCkOYm1IUJ9icfHu9ACjkSQUMCAqtVw/8YzawQAs5uHsjjVRgpKV/Tv
# DATA LqDNLCbkTMV0tYS5c2FMXgY/mxWEc7Q5R9u8o82uUs7H5nxsZ1xsXOmTuyTBaZmSy0wPIyAqN2xM42K7RqjBJZHncp4svfcE9j5v
# DATA ssbyU5P3zfBMWP1+CugsC8V0V9aljBp3GuqsviGH7VB7ywy4i+cFatfeTmd4KuBOAsgAd+q7Bbhbio3z5bIGx5U3htzJbh64C/FB
# DATA GGNCQYZKMefVnANRPZB5D3UICz67RpmxX9jW7h1iIZP3FzXKq718vs+PPImeoSfqWk/RL2seq/Fj79DdR/YztfIaN+FKRJ02TbGb
# DATA liy16fMLqbNdd4d9CsX7hCzPUXRUsiWfla6zdAJwCB0mns8tLZwoWJzesDamaZIy3bHqTJ0FxQnTKx64KWjjjheHBvct4rFX7n6t
# DATA rs0vVtvOPAZcUoFVK2Wud1YLpz5qpuGXak9uJ19ToTetZNgpFK3CXiAL/5l0fSOK40CmiqyaPZ5NAHqXhe0kZf1USyB7A4jcC2I8
# DATA Zwg56kWiziTsTS2E3Pv6WvHkb4+/O/nlya8AkTv+/SI67p+X4t/oy1f01K9Pvjj5JS579M9XdPF3/PeXAMfRlW+Ovzz5O4OE+/r4
# DATA K6WQDoWvMbRTach2mLgbb+qzZR56ps54fx0ehN6b3VjOYonovdpXwrPf3iSORl3qQPjbYTIZdI31D8/3bCy+U7gSxHU2OGK6bgKX
# DATA tlBE2WmQLVCongdPRc+ooXXXIuTegIAGa014/LfwJBxHLpsRmE7hqjlyy4vm8mByfYoOkwsyODXXV339NJjcg1AkwS8DKMebr8h2
# DATA pH9pTBDXFUZzNBgHlNus6C4cKCd5FrKZM0LnJvMqM53Sho2aTA2lgyLLRVcUXuCj4Q39Llvb+7OQGsU0or7th3H6tADrh55+8PDH
# DATA XjqOFCkDx98pbUoVZsY2EFyL0w1oc8vr6GoTZ2kbvCnYueWJceg5Zz1ckvWgsXRnNhpeChfi1RkMl2QvbGQubGktXJ2xIJV0WWYY
# DATA Q+FmNrTLoNhZ2QDQHBaJu9EYHCoyZcxAbXKIZ/MrsqWTDIczdNdYwHsXM4gOOyxYUiSlfOlE9og/idhBId4/ZFiqNtvTSE9Fxtd7
# DATA 8YRP0abpxoQ7gLRS5ZvVMDHKkAOyCCfi51C/9miuHPMBB94R9H7yCY1oHievQxmY9KYl75GOtxxQULCweSfwgt0iZwU0gsxoWjDJ
# DATA DPkBXRxIB/cpk+OOeI857SNx1/BezmjEHB2ckEfrAohMVQnKVce8c8w7x7y7RObdhqPXmQ52rTPLr3ymcREe1bPOMxwAzwHwHADP
# DATA AfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfAcAM8B8BwAzwHwHADPAfBuDACv4le71crZAXjV
# DATA 5wqAt2wFeiMKnsWLq2Q4OjmNluV7Y06hNGjmsqsWtBpBNEdWq1SoAGpryGrWq1tnfnWz0q7Uq2d/daV+5ldXm412rXv2V1erZ351
# DATA vdKq1hpnf3WtfG1lXWtcW1kHtWsr67p/bWWda9et5lVmeK5db/fq82Z4rl1v9+rzZniuXW/36nM3rvK1lXWuXV9tWefa9dWWda5d
# DATA X21Z2+26EtSvMsPtdr3lq8+b4Xa73vLV581wu11v+epzN67ytZW13a6vuKztdn3FZW236ysua7tdV/3alZoKrTO/+rwZbrfrLV99
# DATA 3gy32/WWrz534ypfW1nb7fqKy9pu11dc1na7vpKytl0PlbJXbVT6Qb180Ajeoa95p0OjXQ9qnaWP1WoNfqxaX3ysBkdHYxtzTE1A
# DATA LLi8X88F6Ter1cpiTIJy4FWCoF8pD6uBV+5XynO50Q6ioN1YimRvnommXs1o6uLPsWjqzXIYBfU8Td1vVf1KkKOpz/HVQVNvR61O
# DATA L6OpB5V6vdY2NPWw1e6F5YymXvODTqV86TR1dgYX27xJ33g6ZbFdY9Ezb2tTHNb2M/NAdLMUt2zZTW/UaPAGTWzPZCb64m7HOvys
# DATA 8ho+CLbZtoy6tS1jJdDdCnU9a12KSzktA7PsomsEH0voh93k8NUW/Yg/ZU+V4ucletUQLrAVS7CVheDW52EWoKe2mur9a7JsZX4d
# DATA L9l9oNZ6dQ0zywBqL2jm6S7MnSjIL2+XV8PW7ZJa4w5fVtfYyc1+dQdVd1B1B1V3UHUHVXdQdQdVd1B1B1V3UHUHVXdQ9ZcMqp5Z
# DATA jEq7YWfX2HeUau+RaH9kwh93hVjFXTbbyoMjxpWLqEhxmHSjPUFX0EXZZotGnV0TkYkibJC9ShDUA76KWZ7IpqV7mo3OU2OFOFe/
# DATA oVFqQDoiBhfEFMJse00JPB4q2Ej2S11ekEy7CJkLE19QzbltlFIaqqOdcqFe24VxhIMqO3d++pH679W9v/oL/DvhYD6+s1+gcrU4
# DATA 7Vy23iKcHqoCe58dhKN4MAhfrRTGgxlN+9NXqwVIxr0afP5TjgpPY01cPtZ4+sez/f0olXGRBci8R/fff9Vg4ztRPNjBG27PZ88P
# DATA Sn6TafJvx28ItP4Nlv/JdHjnQpEARACHJvkIQvPjx7FA5f1SRQeJzlmxRDAqiOAFNPVE6JBfqOoMNPGmkOebkrmsa5AoCUGyRQHp
# DATA ORMyDVm6+vo6c4ozOO6tsGQ/MxMNSKTNydPS01kl372LkQWOqzmNHIh9qARAycWWvOEYy0Dwl4W8QIfTqXM6ddvo1M2JuTjFOqdY
# DATA t0TzZzXL4qYo2XnjCdopa2jl42Sk7O7nJd32Z5DGhTDTKu02BbYYgTcbd2IVNOZ3rMaqxaqYRjsvSZdHay3I0Zn7+pV7DzE0Udei
# DATA Iy7ecC039RMZt5ViWka+gg2cMKEeGECgbrCMU2QV/SkL1EtwKbR8PRnz9VT3LsRioTWl1OaA2PKsJxnnCWUrinMEbXxKSgzjWnMI
# DATA +chf0uPoRM8AURNZL/RU5mEaqVYp9XG6f6jsIpbby5Ru1dCo0//YGFKeNqSgWAe8jygV03xYqCcqh2LWsSh5P8HIufBIpz+DbrHW
# DATA H1PmSsnjSUNuoBU8sABQxVNbyFGFM4uCjEso9EnPjT6WMSsxIsygYnqVOUuQrsuR+6qLlxxRvTo3FpMb02Ss2AZcV5IJq8lB/Syd
# DATA jTFCY8sx9JyprnWirtX/T8OnAleAVcj2DCZf4yNVqHpwCQ/Do8yikgFIYg9ftfckYkemjhuDXUPLFGMQsT3kcN2Kp+uSze/H2z5J
# DATA KNPaGAxDrnM0b9AJfw8eFM+y7bUqINOg8nqBQkNl0S6KEha2xlxyLCUXdqkLjw3ZRgnK6QSIDJ2GP+kJRiYop1k3DOgMs1ZmTDWm
# DATA 2mlTTmUD9TmD5Ii9vvOQNVEGe/EFzrJRxxmozkDdxkB15ujLY46uNDNvuLCyvcC/iDAb5OxUaTH097TPAxJsFWWhZo+wXo9CYd1U
# DATA +eXnS030NKCDtZVDcHO8Rebea9RBz7dUfRwtt8mrWZ7b5KWOmoUD/rasvSweE5PW30nglpI3Ho06OjpKfenejxZOmbEHn2yeFULe
# DATA 1rP8hdM1BwHTG2m0VvYbymbsa+Vpzh9tjLHBtly8WVllWh6YeR2zsWVLGgYnDfawR/V0wWC+8gZm3hy1HHxz+Ir5uvDGLEbNX9Tb
# DATA lkqxQOw6lfAxUi8uUEQmEZkuYZusbgX4mGvvOP0qTUETgPvVe4+HAvym3DQ0ZG5urOUbKiLyQX7WwjLgoL6Po2Q8oBb6Ia97IC+y
# DATA +QermSniosgk53TC84bjNETF1aA3Yy3OI6U5yqr0dHTV5M8Y+5g96PJUzDSZYWAnhMw4GUuCWYrqqlRpr4nYwwkZkZ3p+og94PUG
# DATA L4XFf6Sjpy7KTJotcC9EVeI8Qk4eTlg1Ozkc0ZSNfoqHkEPXlXVpbB7IZG8xNi+hSLHjJjsr/qxW/HyVc35m52c+twG/crpweX5m
# DATA wxOf53EYrNqNxHxdBX9Zr/zSD28+G8u+HV4FJ1MmSmap9rWewjPOgjH9nnXJAHybpwGY/Y2Bxsbo/5C7QUQsDzDWN2SMZTNNmOcK
# DATA q1V2/KYc96sZxGodXqZ5/HH1vSh1NtvYb7+GUbyYMl5LN6nDN0ZMKMN85+34jVMR01Yw+TzQF008a6cVS7AFZ5pX/RX0j6IqF7An
# DATA hNorZcL6SJvHLey0vpLxpk+LbnXT2PJGjqwDG1LHQH3HXByxO8dGjU+7ec64fDexu++lZDHpZRo7qhswqd/UqGTuICYRr1loz/Tz
# DATA C6g2awXSAQ/C2YjmQ1gQSKd5RrVJfxdwGja7eI3AogyhZ5+AzAyEtPQyJe8+Lh/EZO/Yi2RsCUXPOmo1w5P1CHXUoaeomdjgEQrA
# DATA 5ijFhjWedfCMTYwoXqtQhtIkjBW9CSzpcCw99Vx5Zg4U1Ttmm0hyGWu5RwySZ5GLnBW75NEcjmkJh4lX2OZBTMy06iaR4KPUzM8D
# DATA J+oQlYwyg5GhnanC+5hR6HRO9os2a7KA2bM07sDLEycWMvv4v538+vgPJ/8IqvXxn05+c/zt8Zcnv/XAzqYf/vX465PfLtKz/+n4
# DATA u+M/031/f/ztyW/p7uM/0MP/Rvf+8uQ3BY8+fUdP/v74u5NfgaKNoIWk/Uv6++vjr5mj/QU98i90C0jaf/ToLvC6f0PBfk3Bfomn
# DATA j39H0fojP0lB/I7+/hZY7pMvHF375k8IqRNLhlERZDlBZGnuFPdVHWqmAOENeBmYV8sfqhEi1DZtQZBg7JwiM248iBQvTNGuqPeb
# DATA aKg9s8Eyo3UtRfsRHqI+KHLo7Nx8L+serhqebZXI5RGzVa1KrZkeX+CKmc7f3Y7CrLt+g75wZWxHNNZfJCqbwmV2daxHMrW1YmFS
# DATA 95KysjcotAsnZT/oJ9CpDwExpzF1pO1XymB2OymiJPcmVG4Le8DF50sWC3VSB9HgLuLa521SZN+ltpcqTKU31JtTtql/qy2YrDVd
# DATA F/v61Mg77LUb1s85rGu89Xaj+cvhub3CkfwiB/KNxvGthvErGcWlJpqkZ7t9r7WpXAag2qRRtoeuSh533srjw+VckJ2UlIZ9lsoI
# DATA p31JQw8bIfuyZCurzzQ9D4VMO+kfTfvDrMCsvZChzg2FLMZQvAmR+oPEM9EV8K5mLnNsRoknrWY5nLfk3ecfWaA7FTIxKzrLEpbq
# DATA VRFQOk3GZG31FQV3GraRYXLATqyHLFUGkE351YlT0afQWdqBM8LxpR1f2vGlL5EvvdGQstF8ZUPD92ps97OY7hdguTuQtANJO5C0
# DATA A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0k7kLQDSTuQtANJO5C0A0nfGJB0rVINg+CMIOle
# DATA tVfuBc8RSNqsOG9Ej7bzAy7WIOjXy5WDarX8Dn3/+Xw+RkFrCd6q6fnNWj+o1Q+awFs18491/G6j688/NvRrgVehR6vlot/wKlX6
# DATA 4FWbxVrNq9L/6bdGsenVqh7gWX6x2uRrFdweeNWWV/VxNy6XvZZXaxYrvv1W3gmZZ1tVu0FYLy9jWy2pGwHi0zjwK/OAtna97bc7
# DATA y0KpLcD4bEpaNY8MlnAtgFc9q77VPMk8CoNGeyGGlUr9/DGs+NUshkH1gmPYal1ADJv1LIaN+sXGsNqonD+GVW4Sl1TKNWok545h
# DATA rVq5vFIO/Ob5YxiUg8sr5aDlX0AMG80LLuVtQHoyCGmQnoxnFkivVQv8aisP0pvH5vGVcB6k1+u2oiAD6dXDIGo0DUiv02h3aY5u
# DATA QHotso6rzUsH6fH2z+I6675UnePTfW49tMiiy7mE/GZ+1qMzgW0suGwp77HpcadY6Ub7u7mQ5wh9b0c0rsdhQeI+7/yusutblrwZ
# DATA zje/fq9C5snapmtqJW2+sz+3aiUdwXh641HOcjeOBRwx0L5wbAwrbrkEVFvmgGY/nBWe8oIt4vlUbcqXBgrD8ko0sLyyfDvUwitK
# DATA iDXZrNYsn0xU3RjsEiarOOi0VkP3shIu2GWyZhaxWNtUcq1qpJzd6wuHpwKo9SunUVlBbTcfdRBABwF0EEAHAXQQQAcBdBBABwF0
# DATA EEAHAXQQQAcBfMkggKgLaqK4x9ZpIcShzwIkfCcFlmEr35X84NNhe1Jb4u7/tIcfi6gtdzkQEY/YU8Ob+kpx+2m5UCnUCnXqI+Pe
# DATA fA+pbtvd1Y+bu+/y60xF3BkVYvDfRrrb21NPWL3e7t3R2lwCQE6PWFn81HtklHy2d++ZfoP0ZHRF2bnPVHdG/4FeZ88xxjg6trP7
# DATA WS4n7/IhYG0rcobuzqVqtHePEsTHL2GM8rwdzY/PwSEJJTn5qTB/FDT3SgqCt8vmXH4a+tEtdd4PHUVWK/do1GUJWTllTPVRGHiP
# DATA 5NAxkjCmDpYxdyZhU7Z4gdz7C/X2XbH8l5fNKSmZJvv7g1xKCjG1c9QiSRIH+lN8/9gUgQIqJntcK7Xtn3ag84jk7hb2cz+9TZMI
# DATA qtgJDVkRZcyocySFxq+ht5Vf95vlV6vV8t390j7dC2PxJ7jhPhv1Ozi1UFAByjZ0XN7Vd0fPxskIgm3h4FE4HD9J8s+W/cVnb5fK
# DATA dUSIEjKiItrZR2D6i9wNJb14xCubuJM9UDvyKRnvLAuxQcUkBfhQMpMFEwF33MGH2z4zG5Oe1+Qi5cTrX77fvMt1cc+ayKCkC9Uy
# DATA VuAEAAk3SsJ17XM1J2FlfI1g1NXhs6zu31VV43PdBngKPMV2Iy7C+w/2DuMRTaxKfKqc6+Wz6S9+oS4eRu2n8dT+SXqLB7vTPo3T
# DATA 3puTCdduOZJujdNIH2eR1INf/ALzwfsPKELhYRjT7I+zD/30EOPkksq8ZStKxlYjkv5RGsrdz3m2b+eJlJHEOW9eLB5fF9EjUeCB
# DATA 9KGc4m5HXkTTNN02qd8xU9klXR2fj4sHNK3LdXooMvOYDHm7ViwpUFUKS4LEGj89YoKynuOsfV1avQQjPjVzqNZp2Tgtm2VaNvmD
# DATA 1k7UxonabCpqs1KA/LLEbt7EuguPrlCbGEW2bIsWvrk+AbWrUBkXU4AuP8EHbwfFkd4ZxqPZNDpNx1o/azonc8FILivV8HlJaNkb
# DATA ojShK+skrPUxX4o2H9eFYvwRuizO74SFM6h0eAGtLytNXJwUgNyfzxiznmTlhPmRzVJespa84SlQme/MZ4T24GRZYW7Nks4P+nPq
# DATA 1uvf5W/+Lj+fzXiwstW7Kpu/q5J7Fz9Y3epd1c3fVc29ix+sbfWu2ubvqi1Ird8LtnpXsPm7gty7+MH6Vu+qb/6ueu5d/GBjq3c1
# DATA Nn9XY0H//V7TvEvrq5g2vFJd3Z6+vgBi6nqoEKSLViKyRhvq+54KWglHZ2gqJx2YjJCYPQCbzJP0IaSWJrkuT0LwC1614AU8HDVA
# DATA 0YpGLKTqYQcBBy1A4aEhgVkRo4Fquf/UQ//KMANL9st42zNVKRqmMG/QimAYBBGmWI3b64FtIGX+/IsJOWirmzqtnzq5mdKLOVPa
# DATA FsR67bKgvLkr2+d1GQhPS37zgrmdtnjpUljnSpwsawjyyUPTUoWLApnxNVjZGyCO+pyIBW4ob+5lOwe1cSVeSz1flhM7lDs0mYaK
# DATA JlSSjKF1Xym0hhMWuYJjlIwhPE1mFdlXzD/ltRcRax3LNJ63dkGHEfN03tVUwAOqoDLlRp7QUyHFA3rHAXYiChVoH2wylp+klzMj
# DATA B7p8Wgx9+1yE2ceakXPasVcpmX49llKuWjpjyRlLy4ylXFfl3MwvvZt5pZF1/ZrquuZTdQ5ZVvoIHoAR3cebkTKN9fEETRMywHON
# DATA bH9G82N2NU8ipYG9IO9NzcUogFvK4Ima4nMdmnMs56yGRRF1cx+Nq7oZ84hEpWv0lTFsJr2eFx4kcZdXP0dJnLJLfKI1taU7yMDj
# DATA WcK0olvJe0xDtNej0EREPeV1UjlKjMF3IHFJef8iAjkyWuDUs8zaKTX62VQMN5aRA/O7q4lwiHHJe1/pbHvDuDNJxn12wCh8XBR2
# DATA 2C2P5ykHoFuN7mu5Jz5z94Rsa4yUGrzOlMfRVMyINJN+HiTYyDIFzVc24I1Dhhpa3Z4G6JW8+8hMCjoejxV4G0GwS+6uh4VtXGX0
# DATA dih32WXu4YwE+uIRckej3yXdnCrvkN7GK+NrkvdBCLtGuMX7iVGdx1U2t6gkYBZLAWvsPJW6VPJpMkwmk+RQ6XtL9edVcl00XPU9
# DATA ycQR9nUmsw40YBiDLr6r7BBvljZhuBtoOhUVBj5FWV6XnrdYnp89Y1jgWQDkDMii4ylIBGtRLFClCJ9gkJryENYnk8E2LKlNYtLA
# DATA pl4qpiHd3sMJdTQFMw5KdQAOUTABeNHTiOHzqHmUjUMpJCZPk2W5j6o8AImeIjMbYWDGmlIyTucTKfbUaaSgN6Se88oV4iM5Krkw
# DATA m/cII9o82OQ20lq9blE7jjHMrfQqr3Mi5xdKTCmsybzMr8yvPOdrfXkt/SLNyjS+i30NL5dIo8lYWMIs4EZ0sW/jBZNHXLKmsk7R
# DATA 6VidMFrKxb6Vl06w73t1w8y/8M5scE5f/Is7+8kQl/S2bpJMUptv+c/H3538LYCUJ//I3MlfMuHyi5PfHv93ECWPvz7+ahFw+c9M
# DATA sASe8gvv+Bv8wzDLb46/Pvlbj9GXX5z8Pf35tRAuVcD0IsZafkuBf3X8Z02vZDAm3fYNKJdfnfwD/fZHh7C8+fO2xzLTmiQwktgU
# DATA xqJRMtvvT5mRIzLTangdxFOoa8gpYjMRm4207UKmFEa9kOGtMuCzBZPKzA0YFJiFIZ9BXcuvfMw7LqgvjAfeJ2QxshHlSJbZHE73
# DATA AleNsVxaMJcHtOR6mVrzR11NBXmUvxmV1dz6UNVcDG8XSbMkY5WFFNQapuw1oSYxdiTLDUrrwkGW99XWqgE1j6PiYTh4mpGayKwG
# DATA bwf4H5Us2LqdEMeNaJSdQJ5N4XXCLkYIA40aRREZ+ViAp3p5xHMDRUHC+fnxAsnylJq32ixZ1pyui2h5SiIcz9KN8ecZ4zXM8qxD
# DATA +0vhmr2yYf1yRvWNBvVtxvQrGNKlXi7JATOgX2P7uQzC5ZKkejQPpU/MngvVMqkkF7Es8DpniGyPOxhnkWJO7rIo88Zn9fAkEVCg
# DATA 9E1trJtzfEOO2yiH2tsEbplzdCNKKhlG+5Pd3djq5x3SHBtrwKJ8kAoV0PtxmplQMvKT5YZd3j2KWQxDQNCE8YjXlgztEtZOLC9Q
# DATA nmEUGi9k3bfQkMq32o1ojBzGZDYc9iOOReixacIb7HqRo1062qWjXV4i7XKTIWajKc1GNvFVm/dnse7Pbdw75KVDXjrkpUNeOuSl
# DATA Q1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNeOuSlQ1465KVDXjrkpUNe3hjkZaVWC4P6WZGXzajV7j1H
# DATA yMslK8/bwi9rFa9Wr3uUb55fLQ/8cuD5jfJ7tUbTazQHlWbFqzbnuJZ0b3sRhzn0W1WvQhkd+MUm/d3yWvViLSj6frFC4Qc/f7/m
# DATA U9jNYFCvFv1yw2s2PL/SKAZ0S61Ypde3ipWgWG3MlUkQNdrdRT5glaLd+NQPysWg7FWavlee1qpNr3zQaL5Tq+bDqHea3UZlMYxm
# DATA zQtq5U+LlXKj2KRIVWpFn/KCYhQgpsVm4xSyponcAkfPb8rrOvEEs6UOF3+dI+F1uGh9qbkTARXm4tsNmrVa7Qy0PK6/mpYnTcGi
# DATA 5bXrQVT1N6Dl1btRjpYXNbpBq53R8oJeHba1oeVV27VmJaPlNRs1348unZbH1b643jBg7/6cb5qKCmcvP7cC0LZBjp0miV7Eual8
# DATA XfT/4Q+18LunrSEsN3ZWwd+sWJ5O4bMhe/LgdpC92iJkLwtmC8iedkCuzCM7p1WGKoydqn+2x6jCdhobA2YQW7GNQI/daoGrvJp9
# DATA l+Vrwc6qNebEKTlhiHYOPufgcw4+5+BzDj7n4HMOPufgcw4+5+BzDj7n4HMvEXyO04bTCEVt81AaX183oDGCSHKI5YaW9qeeoY+h
# DATA Nxjs3dsZLPCdVIp3dUf2OgXz7GOZ1vzUw4fd24N8JeOav1v6JIlHFMBH9B/4UHeNefnRLX3sPItLafoM+frRrR8unEhXAdzGZ02K
# DATA emB2KOhQNfhJs5WcQrg7WL3mYLU7UP2SHKjeVi/8eg9as18yc6Ut4ogGOS3M/STp4myxx35Cc8yWSRIIZI3O9nWfz34ezijy3xes
# DATA 1b7sIPlFq7YvP5e/VL99g2PymZ/W6IdHIlCH0tayk6pyGI2ZJxFFIU2GEYRg+GitVDU+Aa/cb0xkEd3A/Pny7OR4ATLIZGtmjZ3n
# DATA jNAzhQc46fXgmNYHmkX3EIFLVeNXzB8+30ZEfKGayIHcMLNOrkes5jpOs5rnnUHlDKolanRZhXKCNU6w5qx21Ep77XKEbLhP182A
# DATA LCnRrmANjH4yTfYn4bhviYpfm27aBQAsaVz+oZKhsUavLTWLxRhAIBcoWKzGfj2YD8MxZ4415i9Tvr0Q1eIPWd5b+kaqjVBIQc93
# DATA CcLFb8FW5xeNvOgZ5aOXji5cPphFi98dpbNBOBX18iOVvEMkdEydeM+j/m4wuAzZ4hlrKk01d2bGGuBzreFi3xuI8jQkvrueiNDr
# DATA cY6Gv4t9F9MfH0aTlKWYsFLFfHuRhWG2UTGMyYCfjalBRhesRt3IOtE5C5qKMwQPVhggYnBfsET0HGsym5ZJkHnHJD2ktYK84ZEx
# DATA P6S3MTjKDABpK6qb5aBMUR6TA7v+qCZ0lKlPyYAmJ47SFdJSHQAWta6UpUsFVSAWl/IeQ+A7GnkMXhl1qKC0/FRPUQ8o7wtGIStR
# DATA vbOWNMXC05HWSuIZ0WTWbkMkn8uFmcSoJsmA8cUyDojG0WQGIS9PZ5rR8VLuzUheYBa7Q6Wbuhnq8cWZflgGhZuAuAnIwgQkb2G6
# DATA KYibguSnICsnFtetpal4Hcy06Idjhg2HmGHY4thppHT3tBTknFgko3a0OqRCH0UymbF0Hqe2ACTGysEh+EkzwYXMSzxKi51RU6a+
# DATA i0rhIFqi9Lip2iandnzvLV7azOLdPspmR8xdbs/iQddo8anIsKNx0W2sDo9aAHqN3pbVfgZW4ZOysJQFpH/M4NnmCqsI9JkVwz2b
# DATA LM7K7hUauq2k5CHg6r1mCwGsUvX5NdkYoV5u3WF6Vvup1xLuYTPDD2vwGGOp2aj72LZMlCN3/naaoKrDDG/zp9V3dgbxsM0RxYfV
# DATA 91HHnGBTFt35pnzM7r0jabs3hynXtqasxtumJkaUNYZmrnSxGViavTojnVnO4aRrpqe8+UEmqiof8/kwB+bindSmO5CdBTKxnfHt
# DATA Ne/p0CRjPt4mU6EcWb33KGZWUzdimBC11qp4CYZJOh0cKfglfoKVaKTYea1GeF3xaCpDYCRymNglmfYTpScaCvRci8cyUHxkpGap
# DATA 5fK0WLu3lRSmB8tMWYfqoNbVZmB9iwz8kObEA/bdx5MOTRezLMQclToGoLjsjk7NcuApoW7hE7VFh3qyB7xKwLYx762E2T5M2niE
# DATA er9I6jQVxdNUFs0UBYzL4iKyy2olW+ZXa21+mSYnGfYjSH5Su9iPTFbBm8D35PPIILgkI0vehzRmFjxWyYvJCDtS/icFEaPuXChx
# DATA sltF3GGaM0/DBmPcou5FZJXpeLbMqMbajFK9mGTTO/DjiDkfj6xaxa+mCnFIsUzZERNOBmr1VPtm4ETANrgQWrWy0sXTbPwM79/+
# DATA UeYvjLAEiD35Qs4FcIz7PG6HkNRldAXfdK1tMtiiTb4HEB36NGp3RUp0USBXprbZl6m5CbVOZaS18haF6REW9zQRjh4hm1+khzk/
# DATA xRZJgfGyZuTXWcH8yuY17L2EipjGyEF0xG6CrI4N6JfMwlHeXXH40eyWmiB74jJjDRlCPTw7rPQiqloUFWsL6sA4kZOoOkrWirig
# DATA QCOcxJ2l+ZYfiGVvnT0QmyuSDfc+SPQuOK08zSaY2p0Gp4gqSUWJ1vldOo0h9qI4IDKW2DiaAs1ro8T+LwGJecd/OP7SY6wX6F9/
# DATA Pvkvx18e//n460WM2P9z/NXxN8XjPwEAdvIrAMj+Dbiwk1/S9X89/pb+/h39/d3x74+/805+LaEj6K8BHfvy+E8nvzn+5uTX9O9v
# DATA 8SawyOjNFMaXFMKXGkz25+MvHU3sOaBAj2TlB/t4OkqlPqNAj6NkzPxGBqzz0E5tTwzEbgLlc/Y2YqCxXNJKDJfvQh+dCavzG6gH
# DATA iUVCnp3Ha6lib8NcYnb76MjhxGwfiuoIrpomli+Qy8WIxSNrDfdNXUv1L4sssdEUhwBNH4uvMtJFk4vkiYVTQRT0w5SGU1iwZOkm
# DATA vZ7DiW1aahfOFHsQDjpYdYxkAewoA1SHQ95pz0sgA14n8XqYSnjMhWO5P7PKAZLucBjx5BdjCa8jxj+PmL7hdeNougQjdmqlW22d
# DATA 5NrS9THETk2B44i50f0iRnfNE9t6UH8pFkWuakC/4PF848WQrUbzKxrMpUbaeZBtt7r+pnMZKDE7reIYVjs4+gk9h8WHfEKRAhNL
# DATA XVhYJFqT9HfBYB+MU6EqcdKmYfpU7VVBBOIRTo7hGJ/Kks1QYgAYyVB9AF6XgjV1M7KTVBsZ1jvaJgB8KsFGO9gEWNuKyUBYYhfM
# DATA oLsQT5fZA8oaYPAR7ACsXqVPKTATjxjOca5NVL8G2KWNPWSz6SSWMktGnWgySh1HzHHEHEfskjliG400G57A2NA4vjIj/2y+xwsw
# DATA 8R1NzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cQcTczRxBxNzNHEHE3M0cRuDk2s
# DATA E1QWSVeb0sR6vVrUfI5oYvay87YYMT+oetVW49NitVz0KX8a1aIf1AfFGrBa/qe+Xy0Gnl+reH654jUqxYaHu3CH3wQGLJ913V6r
# DATA 1egtEMYA+KqVW16F3lFreLVWsUUXKl6zjiADLwDGy/MRdguvq7bywQb1ZrfZWwLmqpYtMFelFRgwl1/O14d2rVGLlgQQ1KwAqhbZ
# DATA q7lYJWrLyGCVxrbPW/lSrTa8KuVDJfCaRfrL94eVmk955CFzy5zFqxNilyLdWQuCftBozpHOzAMLpLP6GThl3DIMp4wbmcUpo3rU
# DATA aIQbcMrCXjXHKetVuo1O3eKUteq9RsYp6zY7tXYt45RVmvVqvXHpnLJxND2VUobxRd+3AebLcpRV2U1WavLyGIa03UUSmAlZY85y
# DATA M91a8H0voD+VgJ2OOTSX5KiEoCK8mVNNpco41ipmujv39kqNfYHsxpuzbcTztAbhpdNVyMVvzRCeu027wByyyyG7HLLLIbscsssh
# DATA uxyyyyG7HLLLIbscssshu14yZJeyOCwOVzc8SvfeD6f9Um+Q0MQGZt9Ht3AYi1L/A5g0d9Q1Ph+Fi/KVplkwVKnVsPX50a37Y5rg
# DATA PYOLMhocUW7cRtC3KVd6M5EL4+NhPUvnSp214lUkkLKA1NKHuUJ1OAsaZAhSjt2EfEgbB1TMGSzR+3OULXfseNtjx+648Yt63Pgs
# DATA eK0bcAyZ3Xfa37WesiUCVibeS48qL+Fr3ZTDy8/VGb7LAG7lj1tfMGlrrjKcFbFlOVKzQ+QqpzMsCOQZRUBeqa5wdvWr997iCT7r
# DATA ymkdOq4+EAodKb05OQhrqs9hSE+0k0Ocdo72ZwPI92nZuSHkRJMe1PC7swlX0HAy1NL36kw8v1tH4D7Z1jEZv7xtVkdBU8Ioe3pY
# DATA JG2zFucUfiKPN6eIZYKl1gGnDXp23BZworId4cVdsslmk7YRnnxJjnpaYTi7ytlVa8Ta7MrldF2crsu2BtUa3Nbl6L38zSg5RPcv
# DATA igPtcF801iC5oQY2/+rlxC6ArsUrEGoHiL6W04bniT5d/fEIeguRkmExbjFv5+n+7hwJaMTrQBloRwVhuin9PYdDokRTlww9mWHM
# DATA 8rblEvps6llkS44YR9jLmf24Qs5e/BAA+tiCLWNscaXBfufU+Orns35VX8ggXM3ysjjbMcZ2HTvKayLMnhKmNMFdnenYIKNOiat6
# DATA 1ERVf8/hwtbG018TyzmCklpfQmtVThdRI+eqblGSUKnuvSZ7TVU81RqjreWbXZLeJT6QFND4q5itdySI81GgLGaT1b5t4SOlT68Q
# DATA LyGavdEHfBOuJ7sBc4NmrZToWSwqLjzcocfRLqhPZ9QLQas8ne3vR+yBBjCCVyZUB5FMgLEAVIlVpTEKc6AjACoGmsYlDDT2jat2
# DATA BwEVMuVn7I+nooEeDBSCw33DiIUCFYzTVEbybtxj6ZSp6A+xsrOntvJGJj4iRw9pIo7GEnWiTJKIZZXhaURkvHBMdQ4D3KZspxfE
# DATA 2M2NYM7cdebuSnN3wbRxFq+zeFebsDdE4fABq+9Bs7iHQSYesYzZcr6T5stmUoCTaBgzoqOwSnXvLWEKLgw3LGy2P4u7wBlmAyOF
# DATA Ru21OwOAkIe3eRM4D01YEDg099G4bpim2vfEQ/2PmROA8WyS0NARTvWYy3b4kBr4DCaUsgPC/Umk8ZWLQ6bSP6SQujRUm+TAVbUw
# DATA cLI0IMRl2HMUsSacF05RoSnCd21quyZDRs94exTeEQNqQLm+YkYgEm/JAe9vUgxOzc8da4YXNnIKKORZNOnE2O+Yg6BKhnPBsGif
# DATA JVSovGQl721wtrgbZW8aQ7v6sLn4LgaYgFgJd9170ZT7WU4GTJtwOudvw8E1E1mPDzeAfbIujfe1HKXp73UiP8SsTbN3VN8PlcmC
# DATA aO5pMBEewfojFfQgLTAdIzXUTm10iZn0AQJDT3kEE0xttOSRZcJDUhuWdtSNO6GUoMJnIisXarqFOYue0Zg3OFqXyg/4SLExvxhf
# DATA otN5n3d6qkMis0kBnmRWGB/q4ufpoyLlxICfKPN1BCU+Jf5pMdI4SXmlypL3OIqeMiUEblnmeSAv+VZVLbRiZY4vw/5T4YZAbREO
# DATA Yu0oDlOe1Ib7oySN0wUyBxtip+l8P0moY+L8zLogbjVbk6LZp63HoAvhRFtubtUY4N5mJ/YlkKHfR/XV+2CouYaouqL/rqcpl0CJ
# DATA fpBzlqPNUnkLXfYSSNHvxVOelU2o24IQpEAhFbOGe04RmLwEWPTDgbwTHSSnNmtcPM3qXgIo+j51QLrFo5fqGn1dLlJ4iybdC2Yn
# DATA v+jzN4uLQ09NUxuL818BwTn+9vjLk18df3vyj8dfeSdfAFFDX7+iy1+f/HaRjPPPjLr5F4ba5O8+/iNTcjz66ZfHvzv+6uQfVCj/
# DATA M7g4dO27k7/FE/Sq39Ivf6YX/tE7+bscaceC6Tg0znNAFmYwm9GuFUYWPL9AehRkG6pwgXvcbR0Cyn2oLKr9iBWDn8LhLDjhqWYl
# DATA MmSUB1EwBPcH6wk470Vhj9/i8De5OSa396um31iFcXnoG0la1i1y3enxPGz+Vowc5kae6k36R9P+8CJxN7zJlqY9fdT4Ls8IgNzj
# DATA rZi43WFvTi2xC+fdYJKbtDHH5HqmPdbYKaKmw9y/DMLJUC1NZZPPOBVX9MIeatFPZ9tW5hJUWtSLYVpHpgsc3Av4m/X1b7XxkbWj
# DATA 68LerI+5I964QXuLQVuDbbYbq18OX/DVjNMXOUxvNEpvPkhf/hgt1c8k2gzIV9cWLoNUY9IjhOR0PiF6/0W2iYHtiX4y1DAYq0xk
# DATA pksDGga7sMsJZQq6IVKkirHcSWYTYVNk46tOuBxlp5cgrzj4zbg1aoqfG4ND41zXo7cZt1O6sTsbRHpLJC9hwavopeOoE0dpwcQ/
# DATA YxcrR+sgFtdrRJ1t2IumRzlXoEoH43QZE80o4I4kKp8gB6hxgBoHqLl4QM3pA8dGc45N7Nersb/PYn6f1/p2MBoHo3EwGgejcTAa
# DATA B6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejcTAaB6NxMBoHo3EwGgejuTkwmmotqnbPCqPxe8FzBaMx
# DATA y83bkmiqlaZXrZX7jJ+p1Dy/Vn2nGlTy2dHpNcvBIv+kRgmo1ho/8SvVef5JLejUmsv4J1xK+WCqrZZXqVX+o9+qeJVKmf40vJb/
# DATA qR80vabnNyqeH/j0rqpXaVU/rfj1ol+lMgQxp1b063RLkb7RTTW6yacHav+x0qJHK16VQqg2P/XhRa55NbqnWs+lqxY1W/XyIiBG
# DATA IlQkE77o+82hX6N8wYvqZeB55tLaaXVbYWdZWhV6hkoxJvNDsWtq5SBj19RaZasC1+TL0ZLa3O1E9U7vDOwYrsiGHcNtwmLH1CqN
# DATA MKieyo5p97q9eo4dQ/FpdtoWO6Zab3FAwo6hTqIVRhY7Jgja1dqls2MG1ApOhcfAafR5dquhvFgcF5W6RcceO/cq9G/z+7a53WDz
# DATA IQvydCSNzZvhzXayt3hZLIzrqrRk/ZQsLA9LlV5d/uRC85RFY4AyPIqa3j9HrpEinksxhQnLyAvkj3GNSrKbMK5sf45vrfGoIBqU
# DATA YT79Uf9qC5OtVx4QV9JqNijLfNbl59hLM2JlQA5q46A2DmrjoDYOauOgNg5q46A2DmrjoDYOauOgNi8Z1EYbhFra59bu6+tGM4bf
# DATA 6F6fT12oxwroA5d2rZ5KmVWp9u7FuvfaY5N49y7a+Ue3HmRqXjisYsm5jCiHlaYLpq95Zo05+eDODbtzw9bJF3d62J0ePu308Eqt
# DATA yUs5VfwGai6U5rLAzcnia9WfuAC9dGjN4c2HUfSUTzhKmz2j1lw2tlyc2lwUDZQqd1tWSShDtPqgcnRfguycPm+swG1jKtXuBNpz
# DATA Hs2RosHRJWjOvTvCoeap9LCpUsqGvdzLBKovQXzuCbu+VBrJBFG9OdUJGjuKUL/uXoLu3CM5SgwfIJlyKskGLnAp5cracx/grHVo
# DATA BOjQ8mSEg8lC5iX2Qs0m0QWrzykPjJGOzzQZc8oA2eFWnRBzapYyDF3ANNeDWBL1mSi8SMBDQnXusD73RqVMXbM7OdIZnaEawsEh
# DATA uIXDiCXkcQsWqsjQGAxK3ntxzzSHAnAPg8W2qFRUR4jKxOvTj5MIC1aDI3mSu5fDMJXoaKKQUqvlOigq72hs8OaKdjVNKrDEfqAC
# DATA oNZB0ZT60odvcKJOxEMnkx7t0ZCySjJA54o+7k/d5Agn33mbAY0nLAVAI/W8xM/cSPUownFAdYpbJq1yh4w7p8vGP+cnjx1y0tnv
# DATA mf3uLPYXzmLfFil5jTpAvJhvFqLXcyTfiln+XMFRIHo+8ngv7xqI5BXLB914OY3L4ENmIkcXDYe05aDOSoa0NinoadMjHKsy1UEm
# DATA fiycooSnKnMFiV0NUopqdyOIjW9M5GHQALCFTkMb73uD2TAeJTOaIhqbaESVPIGIzTgaDCDtjjG0rxTXyf4albwftUVunwwTbLqG
# DATA llKfTFKFOWCejX67HY23YaDxXZwYHYsPYBdREBQ7qrxUayyzi00+Pj8S8TaEoxRa6mHKEurSQrTG8xAS1pN172c3tJd799vSglIy
# DATA L1Neii557yfpVNt/Ii7E7B8d67vIIGlfYC9B+Yb6a9gGELanboSqOsuGzMfkRReJsXoGZ6s5W80eGZyz9eV1tq5mTl6nhOP7vFip
# DATA 67MSYOOj1xaUEtJ6DEc4gHabtJ/MeVNgNwIDJtmJph2HJe9hJgaIUzii0mbQPlyG7DQILf1A9mmy76AXd7yUpvsd41lp81ayTDNQ
# DATA NBc31IDkFIvjI2v8staHmIzCyUTzhPhwCd4Dr88SI1GdcVykXap1blRS/qT8ZMqTpX/MgIjmCuc4sCMRhyNPK/dTMhhYKVhKgDSL
# DATA 51xN5PNrsiVAvdy6w3SU9lOvJdxhZu47rD5jxBwM9NJoDH9ooqy5+dvJbuBWlRyuvmefzR5GZvGn1Xe22U5jjeyJWCn6zjuSqiwf
# DATA ZDzW3kJZgbb9fBga1rgK19qMlucznHSNE54X/MUdr3LQyoE5kBTvDDatX5bSuQpNZpwT900C5mMseTlmg+0BRBzjCYRMUe8zsxX2
# DATA WlFpchZEYrSImZnWIKVhbJh0I/bjT2HPwvDTFpyglGxnIhyQRqozYqEhbWRPvZ/TgFuy/asb+lI9s02OLY18UkzWaAkzAF6x3M2N
# DATA iJ6xnK7ztuxWxZNVvi1L6PHqEtLVWArp8Zh9sPkSombMHYl43IF9gVZmn+wfcYOGntR1ZfVb7ECzBoLnZRVEpFYTqI9iyoHSxQ5G
# DATA ZaWcv2zsFNz8gnm4acE8DCcDFpUNB0NdMI+THsNYRzSqsWbqISZ5NILu5+dmJe/+QRJjZkx5b9z6Bdv1zaUypv4Fk7OumiVienju
# DATA 8rAjfmXlkfW9W5bHX68uD92LS3n8NRksCx3ZrNOZDVhNFouA6iShahx6sqpYetRL8UoCzmPTkFHy3qHWdVSgIiQzJIkHonI85F4s
# DATA GQ5F/pmMi6GwxOinGDlo1ovPX1BZim5+MT3atJgezdrt+f7sDRaxVr1ZNPokOcp6MC3GVfI+jGm6251RR78vS1FGPlmvCmUWHpja
# DATA lFedcCZ0vHOXhR3tm9+JvbVpJ/ZGPOnyjoERHEDUOEZW4+mL4nV/Noy7RSwUssS4Kg8edVI27CEtNIVl/mGoudTZOr/N20MJm96O
# DATA QiLjSW2bgBYy3EPnLqfFBJ2ptPL2n2xjtO0/c0Xy/t4Hid5wqDW4xeQXi5uX/hlqGdKMBdmhS1ktnF4OE+259nhlLLS0n0Q5FNr/
# DATA cfwvJ78+/t3Jb8AqA8aMPv/y+Kvjfz3+lv7+HePR/ugx7Ozr4z+d/GYRjPZfGaP25fGf6Nnfe/QXB3j8dYFCPP4DfWP0Gf3vu+Ov
# DATA zEtskhrd9Ofjr/BJcdT+FVQ0vF/e+93xv538o6OiPQdQbrPNgbe8JtNDjV01ZG6IFwt5tcAzI95mFcHE0ywAQEPhTmAZGeoABM6A
# DATA DnQMuoEiulI9nkx5zxie68kSlnEKwNOxlpwGZXk0BbHzHT7N9vVxF3HV9LT5Ark8hBqNFuEg2c8QX7zDkF8+z+G+04uzbvqteGrh
# DATA Oy6OoQZTWp3bQA1NZATnbHD4tNNL68L5ae8LBtxrk3GBHV007+/TuGOmlwVtZKUJDkMhI2HIIpno7tSeVsxvFGn8GVRSoqxzYp2v
# DATA AtlUshw5idizyIRZfUxgSEUkeA0MVtMFttr6ernaiJlrZdcFWFsffQdYc+P/BY//GsJ2hmH/pVjeu5oh/8JH/I0G/C3G+8sf7qUi
# DATA 5pNuRvmb1Xwug9uWTzgPkpwhBjpmUt0+QkgFOcM4mcmrJK5TATqlwxALX2bpzZN+qR2lcGlFEyxNcqJpoM6OLajodeOeYbtRso88
# DATA RTLZkNk2UeYab6vBkRUyKNgvEXWeYmxSaDKuY8K94lPDvBNIaHNxynuo0qnQuHhpNkqnYiogXzLL4a6imIGeNZ1RCMNwNOvh88Q2
# DATA EpTnFX4CtmkmR8Vk5JBtDtnmkG2XiGzbYHTZaKKziUl8hXb9Wcz681r1DtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzm
# DATA wG0O3ObAbQ7c5sBtDtzmwG0O3ObAbQ7c5sBtDtzmwG0O3ObAbTcG3OYH1U61fFZwW9CrR73nCNyWX3Pelt5GtqpXrTU/rQfFat1r
# DATA Vot+tTKgfyoVrxl4fpl+qXp+hT7Vi5XqoN7ygrrXKnuVxqfVGl31qoFXq7zj+61Pi81iteFV/GIwl6VRq1fptuegZ36jVq/WlkHP
# DATA WoslVyl7tXLQDxqVg2r9Hfqaf4EJK09hq1AKKvXAa/hFvzks1hperek1ykW/QV9qXq3u1Zv0ZeOI+dWFmAU+IHGNT4tVKtQi8qL+
# DATA PgWA2A6qdCFHi+OdnPmXRb1GfQXmTlXgTjzhE3bPpNJXMvSb32CQHKsa1PMtwARLAcCw8eTpMrLWk4ebzXy17/X4u+5/WQ6VxV+r
# DATA Tao3FMaW2DhuRhobJy3SwsZFQbMWBHlsHN1Uq9Rz2Lg5kJxg41rdVoaNq3XqQdDIsHHdTqfdy7BxrW61VY4uHRuH9nc6Nq6qjQIx
# DATA CfQzK/hxSOacfzH4vlejP1X6Uw++bwcxx4t7d0hTiWkBW4ERX+8DVuygr3bM7WlSUC7fnXfmibun0Dw4LPAq2YoVMRUNwKvGn226
# DATA VFCqWXnhVSf5YDy9nyJnkJj5EnZVaxef9nLmmXYqkyr0xw+0yc++onhKFlYnB7LTPmzqlysL+Lnyar6cyf2CnQNrTJFTEshWguPI
# DATA OY6c48g5jpzjyDmOnOPIOY6c48g5jpzjyDmO3EvGkVMWR74DiEcU/h7svY9uSZujhN+W71CE4WxgE/OjW0/CCVRo+RFPbkbzus0X
# DATA qFq8hc10O/7ubcqNzrD0Ef03um+dEn/zx/ljePzw++G0X+IZ+g6H8wO/FCCE7HjfkkPjmfItpLhMt69Rc9mxFXeI2h2i3uQQtX20
# DATA yZ2ldmep1+glX+8ZazkaXNBnfZectH5kzgVKHSnkldXMoV45sKoEWfgsMezoQ6XDLCd5I1bZzw5PjsMjTKbl8CS0VkbWycmNNZDf
# DATA EtXjtjCiuiBQ4dWh6dDRETjd4010jzthOguVbBo+rb4TXSplLW79UD6uvpc62G6ScEb/SD4+DwrIWV5sKYL4YLUIos5VEUEko2xy
# DATA 1IUOUTg6CNNMAREnJ6l5QUG8k7DbZDYe49wzNhrgMJo3EVnIFHgOOczOXjBqalHJo1Yd4+jwnI4Oj4fdyVHBi8L0iBvK+XUP59Jw
# DATA ZRKVVv27OMVQU5OVTjVsh8kMZmRWNp1Z2qeaG7FILs6gyxHqUOSq2czJjAhYlbBLBMOAguqDe4cuIlOmVnoOfDx8hvoBf2lbM0/O
# DATA pU6dJeA5KJgPNy6YR1TVi3CrHEED3FIO5YPNBSqRccSth5uNbiAMkkHBUX+EhqN1Q3GOEIpVUAyPxmwbIsMtNQ0RHMDaloxv8aCf
# DATA zFh69Pz6rrmkXFkpnblze2/Tzu39GDtnoOExm1jKyDRBoTkfdgVOk7FuOr14MoQ46WzsqYJJJizBxr+KeskhJWqStKW7m0T4yrph
# DATA s1GfjCqoG9gyHucpklzMr6xErEFyyyJ5srpIzHArZfJkEsYD0UsJyawxhULfpzBOYL8lksNdmvbAyEPVNDTMSaiag9KsBkxYK81k
# DATA ShKZ2JuIsAyORO3t3AWTj/7NbyuPN20rH8qclCao8ZiqsCkY1G5YzjR1ly1CMKx5GOfpKFQ9ximP95jmg0eLjbkKmZWKZrgSCZ+y
# DATA qDVKF57TcxfFXIxfXq3jF0FORD/uvFvOu7WJd8uuYs675bxbG3uxVjrBLse7xcJbBoAXevtJIqJ42rd1Y/Vr1/m+cKTBsz1gC04t
# DATA oZtiw4jah6yv5bxNanmG0Uwj7L/niapaKN3pDHeV20s3TJmUohQlVPO86cqyK8b1U+HdtRP03OjFhjEbSBXeVj0Mecur3sgbjXnr
# DATA dclf7SDjFSTU8kSV69ioluX9ZOpGEzP94IJryleEXtg93Vc93+sMV/ux/FLADgQKLI4mdHcpyN2/4MtSFpZxFMqmGwriTS1fONfL
# DATA WmYSyo+iwIeLdKpk95VtumSXpInHYp6NaTycyob0OxLEOQ0gMVIwGFntzVazfDIR96sQY9EPLKhED1ivcaS9tAWZMbANx16RcD+M
# DATA ZdcVtsQLRopmDyXPQO6yelryuNAKPPhZQBYWr8yChF5lqq1jvA7W1DgeCcYKYZJFbCQIsaDICmo4NAZJx/aRNE8R5guhQGmvIqaz
# DATA ffBreadAtoappq0jLUHJepWZ7OSMLdQjz2wX0HvixmzDaLwssvqFNzyzocaZns703MT0dLbmi2trrrQOb6BaNZ/oMKcLFs2wgWWG
# DATA vg2zk2MFCvkkkmXCVFuh2UMsu8Sd781Tt775kq/8t5zTufca9aDzDUsfC0S45ghXU074WWcW5UI44G/zItzzx/WkmXYSTBbkXUej
# DATA jpjfRv/q3o8WTvvxDj4qxAVxc+sp/sJp2UBYPDu2ou2xOTj4YXjE0xfoORvD7AEv2cnkaGQWBeFP3KeQxkeyvChzJ9AIx+EBz11K
# DATA 3iNezppqC0rdo+wz1Eq4jMUZxwbP/FpXiPVwstI0rWOjSjBfmd58Nh4g1DR+hq3rsgwp1fvK4R5XbjxlmDKqUAfRYH9G3YUNK/vn
# DATA k1+f/IqxZCCIfc2f/wR0GWPDfg+iGH45+fUipex/NT/+8vib46+BIvs3vvD7k18f/wmXCt7xH46/ZBTZr/AdN/DrTv6e/gBE9jt6
# DATA HUBmX9PPXzLK7BsK4Fv8dvIFBfMNYGUnX3gUxpd04e9xEWg0xy57LqxDpI2nXvCHsFy5rr2vgkgaTp5ilS8cRQW4PWhWOuG54ziU
# DATA 6Q8GGZqh4qg0ryFBL8ObjTgw1iafxQNmo1KLDnk3J00sw6lAUiNs1afObC21TGDSkQyUDlpm24pWh3HV6LK5Urk8clk3lnOYqbnz
# DATA h+oKV9QFehnGPXMnVTqpiZMLhpfxPD9OeQMCmgPvDNNRdQSzzUrtwilmurPpxfxcOBCnUtrpR92ZbBMZCDsekh8McuZezGO1V88P
# DATA isN4BFs7HFDlxj6Su9rTy+gMscImEQUsIIV4hC5YzEBlGUmbHBh886ZVc7WJk29q14UvWxt5Ry9zFsCFWQCaW7b9wP9SOIiuctC/
# DATA 6DF/oyF/yxH/0gd8qY+5xNv0shvRfC6DW5ZLsRfJHD0VjxRTuL2kl9+3x9kw7VMs93ndBI0uxj5NYxkx4mgYjjnh8lr0UXJugGon
# DATA qEtYatHIJNmvySOu1HvPiLOlG2LLOOdUpfAoO2Z4nQz4AIKIu+xQGwZUBCli6XVx4AcvfzpKDuV0RFdtLgU2ahxxUfeT2QTsL2ZQ
# DATA xe14gKyCdcegFRqPGDcFY0E0EBjPZc4QKJDTKFkOn3IcM8cxcxyzS+SYbTjSbDTl2cA+vjoT/ywW/jkNfAcycyAzBzJzIDMHMnMg
# DATA MwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzIDMHMnMgMwcycyAzBzJzILMbAzKrNGtBo3JWkFmvF/bKzxHI
# DATA LLfivC3HrE55Uq716/XmQbVVe6c+jyCrRPVObzEnyz5lZa0fNBv8uQrImPpco4zlz82m51MOV2vlod8sF+lf9dnXn+egXpTz3V5l
# DATA GdSr0lyIQiWgKJQrn/qNsuf7QLB5Fb889eE2bp6GD2sEYaOz9E1BfQGH5jcCcMm8aqXYqnl+vQYImh9QxvlVJr/VWqe8rlOtt5fT
# DATA yiyIWhHTgRAC/VKjvdYSkBnFJQOZUaQMyExwbFkLqFV7jcrG+Vtf8qpKuZG9qur7l/iqqhDZ5FWVeuMSXxVU7FQ1y5f4qjqj6HSq
# DATA qhecgVtB5bhL01A56R0tqFytUq82u3mo3DxCbilULvKjRjfIoHJBtx41qwYq16l3oo4FlavSe5v1S4fKye7Coiwz6GGuyjMIT69O
# DATA GdulKeaf/cw8FO7tiDrzOCws0t9qy+hv8H82Dg4LdfF/qpCH4WaQt1JjnVtTT8+yQOcXSGzzXpfPgmdTlUwuHBa3WOH6+qt2kzqw
# DATA bt7ptZ0d5rG7FktVq8FwVlatsecW4pyfFl2idegYc44x5xhzjjHnGHOOMecYc44x5xhzjjHnGHOOMfeSMeZQF+IpzfAnIbTYqYLd
# DATA Ndi5vXufmTnJON3jeiK9FJ9fxtWPrZYvDX/vnmn2cW/nL/hR1XB3P1NcOq1cBDFUOfPFiKMxd9ViXN79XF7dncna854d0A8Ed4dL
# DATA GQKPuXSypGPfW/R3f+AHt/0A0dGh3ZMA2jOaL6JQTcxYbpYVaEdR1E3Bu9PPAJInMgSp0V7qRYfSgYzlVJ6IfdElPsGYSw4yGqcY
# DATA 97RZP8GLJatk8WmHJ3S7JVl82NkJCweFmAohvK0M7YPdH+zE1DTKr9fLr/q7hTI2fXGrx/rT3nDv3s7w3p5fq5Vf/+jWB1Ql+Ygl
# DATA h4oMUoYP51NvkNCcdXinXt79fqW2SzOwLutZ7VQKH90q425+TD8z/D7duHjT3azmSJajBuykHGtVdeA82uP47SD1jBr89y/+CRmb
# DATA 3sWV23vLCnMnfi1fiK/7watlnZsc6t3Pd0ufJPGInmVwoURafby95JW9eBSnfSWK6ge6MHFaVhwuAkD88QgqE4IDwPMMPdyZqzBF
# DATA XSt27WpBjYfrkcmWXYrkXS5wKominlXQ86+vMxm55aHxZOF8hnGQjCF16FgrZ2hxCx2yZivqSmfmXRS4Pg9dmj5DP2PFUcJ+rMPU
# DATA D9GAi7AMplEfRHNKEU4pYr1ShHVM0elFOL2IrfUiVuqUXoqOxMPZNGsAvGtLa3rKyG5EJW6ijNFV6NiLsSIy7hOxYuaU63Ep063X
# DATA 95vOy1wwQu/l1qtqwVwJ16/Qo1cDLivST3GynHlIRth7R428pynpm2BMlLIrmZJ+rbxMSr9qS+k3KmVbS98PVkvpWwYNos8Rp4kJ
# DATA zaq4WuXl9HM3W/lmB7Ggls8xu1cta/tjta5+jeNZC06/s85h1peEuaC9rw8wUrr5IOI9ZRQLMwgth26VX1TOZEwoTBo4Tfly046P
# DATA +UzIldP72XjGQ6FMQO5Zl+cK5GJe+wjjJrd4+63Z1ct5qRx89GignVA3kXtz/qcM75mVy0o6gvRkChPw/CIR3oN/T6RulLGiLXlb
# DATA OcNozHRpQmfZ/blOns0gCH/kblECvFSFWXsGkjOsp8FwAxZz0AyCVRo0edEZmwq2yP9azgmTDMzNHzAS6hUK9m3pIciGgJ3KN3j+
# DATA xS3yFoabl7h5ySnzkpz96aYmbmpy+ozjWiXuMMajgutIIHMGmcrdW2YiIsAD1nwybY1KL0xZ5AqCU6w5ZkSoCqKcNgzFcWmE0LRY
# DATA w/zkYg69gG02NvZbeLS2ASZ8zQ9FeC4SwixcpWjflBiq0KmZ0jCji7In/XSGaO7zb7P0iMbcETO9KIHSWRQUhEimR3qgZSA9dxfp
# DATA Ux3ouJ9Mk/1JOOahehzBkFbyvvGEpcckiflhbxoyVvn9ZCLKumqsm4ebCiLZsvwktWKOWDg07sjQtx0qDDK2CaqOTXz3WJ06BIoc
# DATA +nD3hZ8mWIl+aONF4SEHYYCl1uDbWxf7uMtW3drIzxuPkgKDFBCIcGoIwlDxnxrQc4cF4RT+QmsSZ8p6wrLNa++pYmmjyxY+gdVr
# DATA h1J/16TpPnbYjxKQW+eTJWZCnhu7oKpoKjKZhQ/h3ldvRr6S2dYHwVchGyQL+AcAexF5rCV3WLYNRk0BlWgkSQHzDt7bZJaq/FAB
# DATA x5QP9w+SuMuS1KzSBoCCZCkNUAkTY4eQWhvzSTfenbJ8Ss+x/huhiSgHuEzKdJyxoJ4Trk56MguDDt1wmHSlcaPw+LIpK08fnkt6
# DATA PfjUddlpDWspw4I3nrXJQrGeY/05boRhFxaQN+E6LJWVxi6GF/MrPZDYadAhSzulNrkuiY+BBldwrykGESuJIJTJC6lniKHtRd0d
# DATA pXVMz/dmg8GR4q2omLIbJ+WKKuke5kiFrCwofcJhP1HqiNRBYicoFfGkj3YoBYY+fh5RK4bpi2dPO1qYs6U3VoN2pvMLbTpvywq7
# DATA ZnVoe8//eljYE4wEGnbJRpXU9/W0sJujJv1cSKqeRpDI9v1rltdFQsXyCtkXzRSbVxxfihRT7jdW80ah8i40MoKkRqRi1iQD2x0a
# DATA jXUndu8D1i4RrhhNVVifWCZN9D76Hfe8FWeWM3oPSGaPYJcLjYzqTXavzExg08ru9AQWXgwpsiN1051ksKp5ir0MOxfVl6cW4TIH
# DATA 41pMCFyxhuS8oD8OC4xliMcT1Og0Ms1MFJxDM12VbTZk2A9xF9m5OW8r2dwQLba10NnS5imk5NSMRcm1gbuwzrZg671oVl6GNTuM
# DATA 2kr82qaa/S/HXx3/S/Hkb4+/Y8rY18ffHv+e6WL06eQ/n3xx/KVNGDv5Na4sAs7+T1w+/h09/BUjyr7y6MuXdPFruvwtyGTHv/P4
# DATA nj8w4+wf5L6T3yqQ2ZcgqdELfk3//laBzDg+XyJOJ38HBhrzzn5//B39QPf/0bHNnhdbVho5Gp4WX+clK0PexDoQzeFEXZwnbwkF
# DATA N0WrRxyplf8YKovMkBfvUXLAXp5wknmVLBIimsdalNk789FwODPbps06iqummS0pmMsjmolPJV14ubo+f7vsIDB3P4pSGoE6MmBz
# DATA IV0w2kzcS6LnD9eKLPwxtcCBzTYqvAvnmt33LL3zbGZgagAvGkNIZzZgCkf7CH/jNIVyz4F6IhEUO+fBwx/T/aJpXtCcCr3fxUBM
# DATA 2P45ALzYo4uDBZ7ZhjVztY2z2Oyui262YVIc58xZA2e1BjTW7GxGwEvh1LpCA+Ayxv+Nhv/tRv8rHPylfi7khIU6u5YWdBlks4VE
# DATA Mt2MsipdjBYYZ7Ks7FH1RE19VUBPBe+dJ08ePi6og6VqZZhLhveMTsh+4JUdTgZGaDglMprSRJWl9jzoPNVj7qZ4M1MVPMprKIPl
# DATA DQCkLO4Ac5YZAXnA2XgSdeEbyRsFtjFQ4GaKzsKDgTHqKPOArQJwqMQ8FOQUxz+l12R0M3aqpEcpH6VU97Qd38zxzRzf7FL5ZpuN
# DATA NRtNfLYykK/W4j+LwX9h9r7DnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw5457JnDnjnsmcOeOeyZw545
# DATA 7JnDnjnsmcOeOezZzcGetWqtev2s2LNqr9FrP0fYs4X1543QZ5y5KvOYEia0rVold1jMr1fyuV4VlpNkezOXcd1mFES9OXxTtRkE
# DATA guqaxzfVJIuteMi7JR7CvsriUZ0/tFbJolGbx9Yt44XVLV6Y32oaBlWOkPZXtW7Tb1QXa06zRlWn2Zc6ZyUvrLdbnXApP21d8ipC
# DATA Sruk5FUsmtfGyaOHLix5VWF8XVLyqurprZJHD50redVK5UY0kmq1eXmNpFr3z9FIqs3yuRuJnbwLbyS55G3dSJC88zYSO3kX3khy
# DATA ydu6kSB5520kgd+8EY0kqNYur5FQLM7RSIJG/dyNxE7ehTeSXPK2biRI3nkbiZ28C28kueRt3UiQvLM1EhvYWm56tSA4qNX71Vbt
# DATA oFirD4t+q+7V6gfV0wCqqxvBWWiYbOkaGiYbzRYNs9quV5rBWWiY5Sjs+RYNs1qPmjVDw2x3Ot1ux6Jh+oH8fLk0TLWZV2Z3lrNH
# DATA LbsZPiZP2MlEt51qLV5jX7JtIhcq5q+L98xvVVhcMmvyklmpia0ysmiWC1UtmK8Nuc6rZ/nH9Cxw+WbD7G6aTe5PwmFuje605Kpn
# DATA lizPL96gV+oX8nzx7syLuGqHpLzIlyISV8BCIFhqWER9qmqXXy5otVrwwGwH72SP0ZJUsdtwwfe8uF1oJffT0TodrdPROh2t09E6
# DATA Ha3T0TodrdPROh2t09E6Ha3T0TovgNa5iObcj9sKoIjVOZieCo6pGVR05Y5frjWDRv1ubs6iHuPDw3hMIw7JMJ+NceW2jycrtbuK
# DATA jfmmOsYO/YDRtD84MpwrRiRSTKhevYX9/TsVxiK+Hb8hSMX3cM5cTimPB7PUg2Czp17Ez6oorXr+vlcJvm/elgntyLyU8uAgYlTn
# DATA DsXhB1jj310Wks0ytM6ZOkEYJwiTE4RZPHTs1GGcOszZ1WFWKilfpmqM7qwhByHtBcXFSg7YaMM7bywJmZujY3YVQEMZKhn0IQMZ
# DATA q3Dw1VNAgvrJXDef5pBtcCMsBQn6FkeQbyrrOw1OcDVN0AznYAmqzwibBUvGGBR1Erydv4nfOA2IaAVnkmJfM6kJTk9LZYtkiLWB
# DATA HgBeUTEJdt4/Pb76ORNZc8GK6WaZvmFMtR3E7RRCiZAcyewW6rrGcXRadckCycCT2SUT9cZpMa+vifVKyJ/pAvSUicdDVcjPPfRv
# DATA GenPWIiR6f3QM1EdE5YHN4+ukdeBbcBFGg55DsDLMywIo+aaHZpUsVo0Q02wN5KmNwXvsE+Vj4zDyX5khaZyt9ejvrY9m8C3gedo
# DATA cjWJoNAUT7XAj/JXy8wjZVluVmKiKnUkBjLrYNr1rOQ9SIbsFqOur6DEekZdo/+UiS6pyVxXnggnShcps2UyyOyQ4jWbsG9ViQ9t
# DATA QA180ZRiHPPETQRWTASczf9S2Pzbkk5uilKkvVNiPfLk7ZhHTFFL5PVoiMSNWLWH2tYwWss+uT55yedLXe00dem5PR6XAT5ZFNC8
# DATA aPjJMh3SpQCUXNnpLTFSkZcB/t6CPa9NhKV3sKrn2jveENPaGBpbyn0r8h/jKmMWHARIRDQ+w6mUuTI3N8FhPs6m3Rqv+M6T998r
# DATA eA8ePy6ocVjaCw8LSssdEEuZF4nQ4hgqoaFWUmWlRioFI/sZp9m8QYPtuIHHUwzba4iKj6UzkA1v62GR961IqEqsU3QfSqAjJY/K
# DATA seMEUcK6EWh+0agDRdBRRPFTeqwFqr1UXft6mU3kWfOqrGvRnPkO5JSoa8FZsaZ1tBVMkQ1udcAwEn+GwEhh9ov2PRvQkyMliali
# DATA WfIeak4NYs6rY7ojC71eGA9mk3U0y0cSDBauVvEsXyIL3O6vnQ3ubPClNriqJM4T7zzxOetupfF+c/TbuU5jpM5wzqEnnkLjgRdf
# DATA TZxi417Cg2RefFy70OfpZ7MxcIIl7yfYI35kEC10R3fWgYjMEGOxkTY2/nYmGrO9s7GQe6ZbIM0TX++9pg2/xzjmzQ0b+hWpAmDL
# DATA jEP1Ba/dMVbiVHrv6QQfRZgbr+qIs57sjUlCYzA17P7SG34sY3oP1OYVt3wIkw2pFC1uFpvGrXfwzjv6/TIYzUdDGarKgDMWD7+p
# DATA e++HanMi1+CCh2GlR31/QmXG2E+qatMu36nGiIIng3FBS22DcwdMcdqXcLsqWivi8X44ojrVtW1BE5n7mQT+3O8SBdt0M/YXlegk
# DATA gng3Lx5oy+v0iPwknkxnUFRnKXErDqqA2czj2sqS8tynTJKBicyPxqyoYm6gSh5NWSV9zIMnZdBgoKt6asXnjiqoO6rSreDSr8d+
# DATA P9Z2Xpb3YvKF3SEN+nqWk7F9tJK4IrWn/WQ26HK7FHN2BMsPG88xtRJ1dSngksf2JVnAg+RoyEGQfQ6edQhxeEuGHiz6T5I2D5xK
# DATA Yn42YhaiCmkdEHyUHCq9cm06h9O+jv6HE5azp3rvsbiJOLt5vUX7jdnpTNY4BRNqbzN6Kers+B78wIzUzMYFEgqQRX07T4xAqh/B
# DATA wU7DeTTS93YV6zFbG1yXmPfFFa3SE4p4Pvzqxr2vPOuImF7PyLgK/WgwVv2ZLHhafRHL4NNAmeSgCuMofIoSlh4TdQ9rlt1oiBfY
# DATA MywFVqBQZD7IWHi0AntqpuwYG3xu1j9RP+PhhgzxF8u2//zzjz//aHTrle+96P9R1keDn6HDiEczQFXHRxf+Dqxd1mu176l147l/
# DATA /XIQVL5Xzv77Xtn3G+X697zyVWTADG2OXv+9l/O/v/zLv3w0E0JEhzqQuMvjDCrFrZT3IhcZ+5FVEO/Be+9Sr8HLnNS+k0GXl/Dp
# DATA gRKF9YpIpZBtu8+HbfT3T8g+1J+T9BUevdDpD+K2py4/pK/6lol5MJ21lX9GX8GRLAwH+vuMTJdXXvnw0f2HD998hA3Ut27deoXP
# DATA 2LyiNlj2ZF81O5t2aDLZjV7tpbd2eTcjTobcAoPvDvWKd0D1vdMZxDSDuXX3Fdlq3UtLyAe4+R4fjTo7eKjg3aL5evOWtQP1FjuF
# DATA igi9mOXWrd1d7V8qRc/i6Y6/e/eV+X2f+ajxObKfqYfoDdQ7Ho74zVlAUQe5VfB+qiKz/N0fF17xPO+zqZwiedXn7Q6FYfjsjVkP
# DATA ex/9erVZKzwlK/NxvD8KB6/eevzu23/z7nvv3Sqk026cvPrTW3SdhodbhVvjeIx/1PePP99V2aM2pkaTCQ09v/iF3qiacoD2BV4s
# DATA l42vq7NE9hDv5U5r6ee7GAumiTpWofJfR4MffJ0L6ohfgoNReP1fyOGhUpw+DnvRu2QX7eOQAm4vIb8eYCV7F3fOXfNe88rLLt/j
# DATA 0zZL06CvqLgewpDZUfGdfyPdn53amg/K+/wVVOJXXqEpNNyUP2O60U48Ssc0Cv9MCp0n/7uvooiRBbyCjkuwAfhDia2JFFOonVvF
# DATA W7v4YRCNduRBSkjgV3ANT06iEvYT8Dbincmtn94v/o9h8eflYutnpTuv/ofix7dv5V+I/yYhpnI/QcLeRPHv3Hp3dIDTPlZPws/c
# DATA 2uVn1EC8xy09l5hdnQi5hSvLDtX86c9wUpdiWvN+4GFDr/pnfRw4XC961iFbN5WJpIoB7M1JF70B+qMS737YUe9E1fkZ9lfv7O7m
# DATA 8jSlmE7DUQdVkR8veDg9YLJTXd2lauf5G+WOmuoqjGk0UbHT1/d0PH9a/lh+0Ddiz7fcxIcSb73bpWK5pR6PRgfxJBkN1d5w+z6a
# DATA zvXifbr3s8935cqbowM5EmQndb4ShMUe1YCPP6vXPqebTSx2daWxssZ6+Vz2WL/sqsZznkzCaWg54MJfMVmXTiMe2TmQvWKxGPn+
# DATA Ao7eciRvkZ2HpyUYvjCZv/CsXJ67tHdL7VmRa9n7lifrx6N0NsZwRbMLK5oqUfiPT3v+jFImPQXvGNyh1xQ8f3c+Mctb688+tprt
# DATA xz+gJ3Fq9bSY6Qy3qw89Z8WMs7xEw2M06qoDqKa9zoY7KGTcUqLJBnVvfM4PZY91CMoefholXwnqGzTfN61oLGvCf4W1JTg2vKHi
# DATA eP0w6TzF6Rr8Q5WPHpwc8fSpIPPlDtdHnGRAwaFTFpgemf4lFSR2YFHfq2h5sGUwp2V6n1okuiv0M7ik9MwfPmiWDMV0Me2H2H8l
# DATA zdX0fnsU2VHEF8WRpUyX0pMItks4OfohCwsmkyMWtouf7d2iF4/CzgwHys1Ijs6bpqpdfXOWgVRqP1NWDPeq5pZd7453y65p5hHt
# DATA M0/QnSRpCYSwHR1OAVd+9LMPH/3og/f+k/cL+fbg0Zv3n+gvb/4PD94reOUESA8TJqeOfu51ObTsFdQ9HUrkqblF4TBfG+WaGijR
# DATA DkufUMHtqCpzm5tm9pKpnXDOaMVT27OsxBIV2M5Pc7fhv1tdriXoLuUpfCqKexcfTa6Xslzfw2EvWJcl/FWjAakfPSssBl0sqirB
# DATA oev+6lU8bb7x24w5LS+naXaxO0nGe/dhcS0LN9VLNGSf7o0Ses9hETPfGCCZVEL5/9l79+W2rjNfsP/mU2w7Pr0BCRfeJMtQYDct
# DATA MTHbssQhKTtpikGBxCaJGAQQbEASm2aXL51OziSVTLpSU1Nd1d0ndeYBZMWKFcd2XkF6hXmS+W7rvjYAKnG6Z07nnLaIvdde9/Wt
# DATA 7/r7YOWquHIpUTS9kOVohdhL2CL4peJ5VS3q1OBvZFPUhY+v8Ycw2G61exVUFowno6zFLpTNndFEAq/Vn8x9NlcWK2w3pedldyGt
# DATA EyOLqpgo1FMNS27x+a4rVadHAQtP6HxkkjixpEs6sbFNJZm/EI7e34/W9iOmjCe9PR63D47tvu6Fqxb737xzvjR10iUyz2Ww55/v
# DATA e52zpcoV5gyIh0a+sz8uyS/hkxsXmFtLyOROBdNLcACmEf32EF0+eh55gG7riQ27MWWJRie8PnCNHWTu8iQ8TU3r65vr796+e+vW
# DATA zJWDL0FKin1p1uuKWq7vIIBDWSQAvIlKso1JKELKrSTs2troiLT6m/RGlo6LYSxfqy3vQQaoCtMNY1K+F9bGKPqGWPjoF1AMeTH5
# DATA kP7BT3PphEOwKW6jZIQZLFeT/lQS/kUChnCzDzENZ7JO/yAQq67oW3Lj12++mZDYmVNqUCG1tsK6ltzBS7udUOqeBL2X+qilPEjg
# DATA fmoPganxGJFtUu6voxSW3h6gH7fZkQdah75Pzw+7o5Osk+IawUZrtZAdaAH/1kzSVgtXrNVKudO8fP9JVYkjjGI/yb4Jtd98+r+V
# DATA xSurV3393+Li0up/6f/+Ev/71kv1ST6q73f7dWAdkuHp+HjQX1l4+eWXCbiD89Wi8YUNY2hjQIsvmisGw0wlvVUOXFuKjUpI2ur1
# DATA gCxM0QqimeLqqvqFPk3q7+N2jrpB9bOL+GAjSwn44vpEtiDqn8eTcbenf5EMoX/lvWItJMyHVki2R7Y+0tdPjo9HnAxPP4Dz5igv
# DATA qfeTUQ86z0RUDQGekRwINIbsKAkL8hOedr49zUUqNwTM95pN65C7BvEn2T+lJdILQ0w7WlRG2Q8zMQXi3LAAmtO6qXbvDo9G7U72
# DATA LgIfqIbDvugrCqaJby50KCuBmJQbzRFT2shAVDH5lGB8cEnVd3z5W4obEniohKW8ISEUHURTcqhKy6o+FjKGpDYVDQA6/DRZkuE2
# DATA xhgYM1ayFFWtJF1+Vevmrfz0BP1lShZfScNMn/3rsyfJs8+fPXr2x2dPn3/0/GfPHsPfT559mTz/R/jj98/+kDz/ybMnzz+EZ58n
# DATA zz969vTZl1Dk62d/gOL44qNnXzz/5Pkv4BV9/Qf82UhQjkDOnnsg16N0h+MeayfI1Jf4Ry48IMmzrYHN+ZHptKn0JYdFOpEMWA+e
# DATA 587kZJird1kf7Zytdn7Q7TJ/gi5neNc2l5WwxjqZToWEY0J3EoH35H0kH0Mt5daMmAusBfS+6Ywowj94IiY2AqIldstdcDTNP0AJ
# DATA sknSY5HoiTUdHMMOKIkQit3sD0pl3hblYjkVZzH6+rA3QSSaoBl0U/ZbMaUGaF6gRGQKtIrX2db5QBma0JeAuQAJzR2JFvlbhx1L
# DATA onfmU8T6rZu2WH9zY2v9xs6dre+7XQ7EbGccdmvud1EeXL6lNPGRb4NveLB48mq0gXOalHKwdpM+nUF6KQecbcuioNJqcdROCSIb
# DATA qqBWChTepTcaRnm25/yq7p0tVq4unVvvy2/cq5Uvy4O9s+XK1RWUg+ymLbLwP599Acf/d3DIP0YC8Rmc+C+BBHyVPPuUKMGzPwJJ
# DATA +Bpefg0FkRo8qsAzePIhPHuUPHuKJT6Bv59qNTaRQlYU9hAOpaQmAS4q7RHZwutDnV5UmVlTKSKdp7uUindT9BjNG/U60h6ZV10B
# DATA HvV6e9itQ1vpXnyeF68sBtPwfzz7DEkfULlHSPyAIPLwYKQwJ0QyYfxP8R0SxJ/SZHyJ8wU/n3317CsgiU+0rhvEVNIDO9rSSuro
# DATA s5eSbzdFB03Fy/h7edb6YG+e4uo8xYax/cfYzUfzdt+QeL4Lnv/y+cdI1vXiiY7A0mCT9oU12NRRW783Jowe+jcQzmGc/EI2gWPx
# DATA 0WvonR6nyt1rjT27OjVbpyzA27ra2FK+8EL+3hLtFdaPfyR3f1Dfu1wuwWGsm7NXa/1DFZ5eKtffSEXZG6jHuUJ04+sjqNMRKZNh
# DATA ds/SGgr2tVp6zh7A5hV9sru8p3YSzFp5xtD98Taco82bhyI/qmbvJPQdHubnv3r2ZcVQAHXa6eQ/gsKPsCIoBpTh2WOkAUIfoHI1
# DATA 1394/nPYYV/j9sSdC79/ac0qAxnGTjKPdWkPT7Iatz2F+GW3Lxt1+iTMOAs0IX+AowVLntCgPhdmB3r8/OfA5dg9FkWUGBoQ2dCm
# DATA dvw2RuZ4WBejdBc6+npZpw9XhoJUl1WAMygxlcZfZM+CIngYaWPKCuBXmsDiXoZtic/J/AHF6N9mM6TQh+qlFM7DS+k3PIznn0RW
# DATA 7avnn8Cc0DbGa+kz2ls/53Mbv7/odrruvINtDBP2hCcSqw627POfJ1wCH+qdIMtN3Y6tNkippfHg/azvrm+xARvIxb3a9N9AFewq
# DATA fZaee/4JUnYY2drmRtUcxjk2hIyolK5tbrY272ztNFcWlxbv9bfW37m99t7au+utzbXb67dad7duNSWNDXHHD9r3s8YK4j70U+cU
# DATA puZL6Exr587b67fJWEGDYFZ84/bO+tbttVutv31vp7W9fmNrfYeKiPxbo6Kt4+xhaQW5d7f+e/2drbvbO63NrTvf+35z6V7/nbWt
# DATA v3tz7Xbr1vp31258v3Vr4/bbrfXba2/eWr/ZJKxZMtTwaqHk6nNhsRUiXb1okFG+EWhbxaDR5Y0qQ+Eq4NfVK1dWrgRL9O9MOw2x
# DATA 4a35/Ge8w2AHQ134kr93F8U0oHrPDsGkzptnFMIR7urNhMzi8hRuEHYUXojQZWQSvoCN8xX0+wnSnC+f/1KYQXnzSOlaIoyf9Ncy
# DATA 8ZWMhb7hshpn56GxXBee5iJAq7G75/DnaPqOm73JhH2g4emmGbJN93bhqz0Cs6PvCkm+cmttibGtZNnWhlk2ykHGuZ+NRl2Q6dPU
# DATA 6EIYRZJUH8pyO0DP4u4BBxYQfoX2mVU0NNnP0IGYtSDEpKA6uOnPGjq9hjN3m9t5B61omiHlCvBGhm9SV+KRfpN2Tf94KSwb3Fyf
# DATA E5GFewl2DtCcJ7zlf/Xs10RZ8RHSWiTFn6EqAo4CMCBYaVWVfv4Lh1Q71zEtAveBnsr85eE8yIi3szGa0PPIZOS8l2QnymFSFYb3
# DATA ckJM41fE1/weO4fcg3epfCUDwn/gt/gBIJuJ5wgOPPAXcMHhR1Ad3lY4YU/MksTnXdw6ivs2z8zLVfAF9OUXfG9IJ4Jh8Q3sL4Cw
# DATA 4qoTZdw5S4Gg1keNVxdRd3VBoGOBEK83dVNrFEtxurGb3lzbWXtzbXsdb6N0r1xT39pGmdLb2Snp7CpJoH302tPWVVlx9Sp60cJa
# DATA 4Tb9A60ckm4ihk+YAUEeDR8aXpoXFDhLIJ2fJ07HDW8l/VB/anFZCx4kRVoEEmkJrj/RFOeY4hPtd0Ur4p0CeixV8BMMxMns07DF
# DATA 7iRQrpvThKB2zvNqYJuTMUorYzNa2rLitm7D8Kzji2NhhRJw02TZx1GVrPLzn9lyrctInoGBlaa38MQUDomMh70uwf/A7NOfamk4
# DATA AAufUIdV77lna/yRupjKnhqTPmM15nmsMTRuoiqu5E8b+XSl5VqPRWyU/1R/3EtL7BDcb3a4sPpHaQJUVdZw4DkNJt3YXOMKUBD9
# DATA bm+w3+5tbN6/qh56vYbB6T0Mn6sZE+5eP1ZdCidedjhClUtArygZMSlBuUzTobaXrVgmAQaL1CZ9YLpLl1RFbBtAHy+80uT8kMKY
# DATA itu0S2oiRUKxMsic4vhlRUTyI1aMgZzwBSnNn0avB3rBt8B1xUc9JhL7cxLvbAqRsH7iiaVVsy4E59irGYldEjIDL35DYwdhKn6F
# DATA /GvR7VBA3ax7QHXLprTS7RcmtG5noRwX0NP2BGVB6+KqJc9+zTfvY+r6T+nF72Wsn8uq/p5WguSXGyhh6HHdXt95787W2x6/FJti
# DATA la5jIOOV3zk5V5akeBl9Z5lxPGAWumXfeB5jL0xxTtdV0JLhWUKDCUZklYMvmEEv/Ij8YxsLgdfQ2blDvbVWMMJqh16tVJpJX0gH
# DATA ZO3/OSE5nMXTJ9qQa7t+OiobLUURJ/UhybxPk7fXv998d+3W3XWlJ4EHnqcOSQI6/7UtFLC+EmPoKb8uCgZRZyOoYcowoj3/ioxs
# DATA nxGz9TVrJT4iQd0SrkQ3y9ocFLx+n84hlJCrqxoNkzvHbcyVV0xPp06wJ6bCn/+7iH2kLeWptdaLnnoDgK9/rAVv5VEPPbMNpyqm
# DATA whhUF6b6RTve2yJ8u67tliSLTC5O4+dE4n6idEQBHWN6jGP6mocOg/plRKo1xxYtZa38uL185ao9mk73CKMZm8pDoCZFysbL1rIL
# DATA kyUsHe3H7YB4yA6OJ/338ZARG91rn+x32g1l0aNcDFbcQbmS7Ke+Pp17VOMY5RLV54xL3h9nD/kvbavhSNQWDgSuVOO5K8L7YDAO
# DATA vXrFatbjZCVM8obMt5LOFp2acSRoD6Y7eogma/wAfuINNjSWxO231mDmtu++s22oLmoZh46Ve44IEdagcc1l0xnq5lwKENo0xkhO
# DATA 1hPa6I/5jPKGgoOgL2s2xeJw6/Y4MBqCfYid7VO+nCZJepl7eJkc/r1eqjW5T2gELV4aM+8VvkX6aOxOOTpu9jKRg7hipLR8MRo8
# DATA IFYw6LvtxVBmtQk5Qttcd6GpBNahXT0k39dykpS81Smj+97gQbGhRJkBiI3Hbkc5msKVU0Tqa4uHoetC1MbPf4w3yCdAtb60yC0l
# DATA ZWzSDNZjdgiyAse2onoh2xqeBsQCN7iyc0TH8i9+L4VD416ion/aLixSr1ijo2kkBluNTVEFAb2C+954i9c4DruGbhfiJTzO/IfK
# DATA 1TvXT4S3cQpqbkVvWVI78a61uQ7uB3UxVQowcvlQRtaeUwk5H6BKyz/Rd/vv9zFaX8O+yhepF1wk4/52099i1vYiVbtaDHcF8JFa
# DATA Ab7LfaUJTZq66fh8hfNYjk8PjUxi9PETkg2toRQP/zbBneAr6QDPQ+out7ofUpUcvoq5I0alLhPMLlFvRGugeBqqaFctLyHMpXvl
# DATA crxKa7jeDikbeS36JV0FSlGAPdi1Q0Zk2nCfHXahZyNy4ZWq9zj6E1slsq/cNUzwnHRJxiDdclZCf1O0K6d8a5HEfveQWQJrIub5
# DATA 0p8N1HHsShaRlA1xlJaGhBBuZJeTjvDouTyNIeukew51VR/wPsLNQaqgrQHnD/R5CHfYFMdLW6A6kg+8vTvfgfq/5UIVkvyPQLl+
# DATA C0wxiMrP/8lQMVZVAjEnWRm4MxBHkTUN6DjRQE0hmXV2Rayhcwu6JhCh9nRRukFkNklv7+eDHuZTsyZIvtT11vHBwlyXBHDkg959
# DATA yhSUt0ZZrz3u3s9a44EdJ4WMgFOWTKphqJXD0lc1tzKFn/+ZMMTGAZCZ+MdoYaWZJUUGWu9JGH/2W7x3WGp5RPP92DIjqsGqQ0PE
# DATA KrwOZ3eYrq5fQt0grZOM/xGS0+IOu2y6O1cLsgP62WQ8aiOQBO8EpZEAvlZjySCKEM6/sc0gmuBRH0N8OY9Sr32ajfIEM7km7cMx
# DATA 4pgP+pRAlvxErwtYCwehM9qKbkhbamIONoa+qRtTfVc7bZ/07KvUvODnHBZSLfyu8D283gs3sUHWqSdar+4fhMIljvieRvWr0pp7
# DATA Lq2FMGKgtbNIl0grNKP2wENQVp9CQaCjXvg20Kdrbvw2jcvIo3jgzlKFnpQ2krNzowlRNoc729NMDm4vyDvVn1l5XcjZPiKO9imd
# DATA TuRqtZu70vkRt4HH5MfiKPIlqhkeayOPGCgeF9BbtrSx+P4Z6dxYbUm0+ImjiHA9YcxixeyiAlqkTl4gRwpXFhdRrMuTy027ORcc
# DATA yUHut9gVTp1MvpUIqi3jMgnQULdfJWdXPb2C7QXy/H0GURr0Ohq1ibbTgn+nznLCjgopyNST2uEfUaH8/GPVgWogW3L0veInVKvi
# DATA Qm3Or8woFVKTF2E3d1M952hPM5RTRsWtOaWQ10Te0DTmekUY1AHNj5B/xMrK/LPhXDvFc6FUDRYtVTyR1wPTtPaiLyQ/zDnhY5tt
# DATA MkpCR7kWclqNOaIT1TbW7Db5mxCMhcPmFStLZzhqFE6Z9lJWSNT6bLkt+4NQ5aPcjP0yLvaqEiSpcEv8xp+viwjB4SDnkHzdtdQ9
# DATA J+0G5V+Cu4FwvLOSCtKwAjl7BmtATEhafazWDlX/KA7Z1qYzusEOhZmrJC0EU1DqnXOaFCxWoJP6NYz4UzJ9sNHokXJTTUL26XGo
# DATA jVIJQd3Nqw/3HEIARX2ylVZtFwzgL5QE7NNhvo1uHfd1fPOYMjRT6miHXY4qUzbN8C0xWHWYgyVVrA99kjHQNsNoT05snZA9k0Ra
# DATA ra65xnhVcBbpnL/H4vODAIdtmLljYDVNPXYnR92TNvlQFzNYVvekuCchqkrEkjh9/77ArCO2YbufTEQ5o65bIrqul4Ai6HafOXeP
# DATA v9xufBQfRn5mD644Ygq3nRu5JP8Y2eslh0eO657vWdFD1gnRAAAr5H/nNsS6adO+0oLfvnNzvbW9s7azruNhNta36cQKESV4ILxh
# DATA pTNmXKRkLyKuM5aH8za5qYBToyUOKJ8yh9J+cOzT2kblmy+tODEJlznp5ghW7UaFsaovjxsY5XstkHh0Q2KVcCI9e4z0SoHC6Gg8
# DATA 2w4STh2r9aODb9IM/HWyOHj11VeNRKxn2Q4Q38oYRUKQg7P73cEkTzbeWfvueiWZ5JwYAf0BH2RWuuj+WHR/cFiGiIZp1chId8mP
# DATA JoNxO/khbAm82GkhH1Bc+CiDqZ1kFH3eJdQizN7VESmWwjImQxNuLsGITAIq3skjd8I994wq+cwtaWsH3ckkSXp+CVBdpPQVLKb0
# DATA rGiBqFwlkNm0D22v3W8xsCTqlVvCzZd4aBWeZYz5PzjuUhp4y5VTMEeEIHSauKWV4kB+WCrKFldJL2y1AksPJteE8qDSIa9wDHEX
# DATA WKTmQRdx2mhNH7RHHaNPQNtvsUqY1eoUbCLDmVYuYDz+mVwwbIXPH9g6ypFij5SRNyEu7QkIn5+wZ4ynJSI/EaMe/0WBT6Fn8ZXJ
# DATA VkhYDoRcDCkO6DAne0YinH+AsFgf3HslAg1ne887ziWsWsR+PX32OVuxUQkFHDUZkj6JTIUILCh4UwRJbGj3OTCZ8r3rpZKHhaOX
# DATA 9+74Y17ql0tvNO7V+M/y2VKFg/3463kGrdw/2RnpIzJfxIfKZqZwfGpvtcxA3e0WjDX4QvwN3SsinBT/uxecHb+a8rwGRTbz2DPl
# DATA Ov1GuG/BLiGnNTbgi8dMAjQXuN0SejSAHD8sESiY45ZegysJ46B2F/eSS8lqebex6rFpWHEwK3gm+M3U8f1GvCJQzH5EW1iWW+KN
# DATA 9MhQb/QZa5Nk4Oj7Mc0CeZ319kgpfqcpBmypH/NhcryQPxPF/lMOSGeNr9pZBgs6d4+P/UYKwxXY8j5wt2HkG5Vlxy8qz9fsLypB
# DATA C8aa5O9Tq5Dls0K5B+weCiVz6hRsInjnunb2T/1WxFlyygkwQcGuzR3h94w/hHbVdLrhtU+GP5gap5CWXP1P/YPrz5yZlAsM0u5r
# DATA sBR+VT46Ji+otRjztyXfarcjnAb1TM+AVSgckuWHHOzSWEsX8EtxvBs4VvufSIf4EcdmevQpMOA80fGEPuXi3ArYX0rQ4Rw/fLLN
# DATA 7BVCFbuHx3nJtm/hxNhpDXgiLqgZNPLuNprUbl/Nln9a7He6Uniue1kwy8F8/hvMD0+B9n79AwUWfhpEcnxNJOkT+u/Hzx4Lj3PR
# DATA uRwOyatil5OdiG96s2l6To57gc1bdoQTyY77jys0209+641t7bjC3SbfBHPzP2BIn1Jw5aPnv3j+34V4q/lRIQ1RrdsfOa4FKhCu
# DATA AV2nP6Yd+wnU9CRko77QMS8C8NIsiBoTF/vNTQkYtMBlhVFYWVb6Z66K1M6ri69dVbNycMz7htph/zq2u90jZLV75LVCcKp74az8
# DATA szPigk0R1WY/pZuPnBHpgTWGIr29uFhMUc5r3XehECXekU5cXdR1Yy8KS8DKSNLcL9uUT1zSZugs/9WK0vVZbDUvX8k++zDQYwak
# DATA S6kytW5LZQaQsfNzZ/jUsUogHeXZOjr5bhKaZLmsrf/EnyErhk7TNQQ9ej87zUu7l6QeaWLP/qSWPRyjKng++7Ly5bPV7571QgvS
# DATA WHsjcDeb27g+x8URqo7jgXa6p0rvfcamEXJDZesfeoSxMr8R8XULOq89lBXJx1TvNBGO/TmtAR1IzdyoVE0cduML2bhD+a9y7G7R
# DATA rkauf605F1yaP1UopYxB7c6q8ldmPp2Ks9Jyigc+j9i43c8F/nwRyw8tqAbbLbTxElZLdJGnuMDoztIq2VZf28HFeMbwYJ2VNNoc
# DATA 21MrvvPd08eNlr/Zk2BOAPBQGNRifMCL5svxOPumzgXQD3HFROy5WifLhviHKKosT0HDUOHNnlYUlZdocdQOv9QMHha54hT4B/xS
# DATA Ocl/RWY1vNwJmSLBWCmYs9+iMw6Fi5oQ8eefqKvdxkiwmMGIE0yca1OHv6lmZdcc8D0auwGtiB8tKR4ExbgBKDar8qU2SxTd9g67
# DATA XbRXssPDjBSE0PmS0hzOIlfzjEhXPG1Mxfoe/PF7NR7i87QPa+HqG9niUdFwCbQa11Z3jwfIz5046zAEiQsFMUhOvTjWUiR63yXo
# DATA UtxDBHCmk4tw77oDY7WpyVqgUTPjUNrU3sBVTEWYxoNNm00SUQqJ9wXEDlKRfMkRKbjZTLSTRKpJyE0M1MOCEQ7PnSJY7v6K+lKN
# DATA Mtj/XWRAcfN6KyrZM1REqSzG39Bi7C7u1UYarYieVJc0flFDlbGXw2qL0JDg1/hoxEDi6u8fCRx6p0uPYU0xGQBiggOP8pAc5dqd
# DATA Dj0Bhiw77L6fRq2Tz/698OTiYf8p7H5kTH9CsVqwPl9wFKjSUCV8gp7iQaEjQgFoWI7AtD4kD8pf2DLTJ9bCyDrsygRiJBf95Reo
# DATA DQfDUro/6fYwkQYZESybz85xNxcSgjghaEIYEFwdujhRcgDt4oGvR8NBj03ceGMqXsGqb4T5ULM+7g8GJhYbFOYV6EOPEIKzh8E7
# DATA UGGfEh/o+DGEK4YLsRaO0Ib4x3GeXboUC3j0uS+TgALvUEtcaojwpkEJU9Tvp6+8omKT9Ra1b5kY1bXvD63twE5ZZim7i2HFJMnv
# DATA xfosqUCgLMNc2fWIkyl/5sbNkmKcbwpLHc5sgepd7LsFN6De4pPDToeh8opyFV69UcJQPFFT1jK8I5zC/8luCL12hXOuTY4joo6q
# DATA 5Mbt7Z212zfWWzvf31zHZUVqBieECBnj9A4YbP/gOOtMetkoPfe1hvy/0v5g0Jux9YQKMyfszKeiz81mUlSFpkHlgg5YMw/zIbpR
# DATA bAl+WYeQTyG3pTZ+2blsZZ5Qj/BnvHY1k2Niax+xAe9zwql7AmzpUwkPdrynpl++DGtLx+Jykl4PbSOh1tUJHmUzmXamfVxsRtX+
# DATA 69oa7LpohfSgYWW+IZ4yQl28PdzTV7aziY3+zOIv8QtHW4YP5laVzWY8v44xnk/imDRkZv5CYvRnMNdTSPcs8j+DkLModtBrsyzm
# DATA tDiVNMCM6u9sgk55YuVF7Ay9REA4cbZl+hw9diQWBWZoRVGEtnlj2v0trk0EuOK62uBfilRMxsGvFNeDlj8G5rvgjvd2/Zk7jY2E
# DATA 6E3s8j93Aylc4ZikXBvLVMdPIaFrKgeO0LzXZG14JbF1o81dEuZZ9Vfe0y+NCrFpF7AyT0X4bssHmeDtEF09MDzaX+5gsbtQSniD
# DATA woKbTOgZ6cToOwvq8o98wRebmrv35E7T+5nmd4r6vXZe1X+vnldX9Y8VeHHttfb+nvNE/b3EfnK6sTiZYVSPqTCfYWDEo+Ri98MT
# DATA Iv+P2DHiJ4iHolwBDJ76z4MIid2CBUBG2AzLDp04054SjWQJo3e0+r/h+40SL8Gem6Jxkj3oZnrRAZ3oBKX/ho9Zs0aKKaPK4gxR
# DATA 6ODVUHoWFe0LT3hU2C05tVhK/qy4d/W28byKHoVz5Ys1U4tPmnAFpashUehnENRRaAmxgHhJ0Iz54ttum4z+eO18h/+4ev534qB/
# DATA T8U2U7dQyPUAwHUynlCfHQlnVWFZfsC0H/UVD/YqeIrfcvxr0LyJaQ1glU3HPUgk90p3wI6+xhtF6zPIESxmyGnAfQCy86d0Pajr
# DATA g86V6F8NJnW1agf4hFBChStsuo++MnZupTyikHYnPgggzA3Ox31JMxJzGERHQrMl8Zfn7UTAJBTBqd/lPuTanJ54hZEyf0TnHbSy
# DATA FV65cS12aHLETs4KBypZJXkoe0WfBL7SrrFBz8hBAFApSmyvFVeZXfgyAsA6zwR9zQE05NQlzNIXtmZ7itnadlLfvcQdM1QXeIZL
# DATA ZrBCdcmuFIZfWn7rQfSRzr5abEgw8RMhBhCeCKliRgCOiw2k/Bk8ywh7OoiLpJj52faPk6ru4N9K3oDHfA9PWQDxF3uMxQ2RcIIQ
# DATA CaJeB3SfdMdFR1LMHy0XZGj6KX7RIzFPrAXV4UVZKINzJHAt2ECNueNm41uHLdVBtGYY5MGdsiz99MBY+vnn/KRplnn/saZeDDVX
# DATA uDscVB3jlk4T5Tqkz7ahF/qP2xl4QtdxU8JsLo9E6WhzFfPKm83hf4jtk11qY3qTWzhHng6U7vWk3QcOvJOg2sPKGydO+9wIui5i
# DATA MnP8V7mR267hMc59To/BCyGTq10jv4CBwOTtF3FisxhtfnQRDPO/4MkVjbsCLBOm27XFmgtK7c4CW6tFRNn1/DF52TKGGnsaTyGZ
# DATA 02eNT5WWT7CC0BnPYkxi3HuQg9t2ufPdzLwr2XG23XMYX1XLBbzTESiZHOwFFwKFOF+DN3ufxDoRszHzsjk6Ivxs7xsycEQA84Hu
# DATA 0Fk6j1E+5QCgMOEzrD5rYSBXi8mTCuQqSbALEqsLhd67SGP8jwMz1jfw4diGPhCqPRc/RQ6DH7XHPDf3hgPwpRoTY1oEkRQeeS4z
# DATA i4NVpQzfvWfAkxSvPn/QZhBNp0PoaFYiMZs+AJWPEGSGPgslyAId+CY7HASZzkE6A0QikKhczsSlo8GgI8OdejzVstqux3tFzFW4
# DATA EecLHf1fNWy0eM9w2Kgot9u0H3oZWooHD/qYsrHfHubHg3Fo/LYxn9P7g97kRF03xp1qfDpEFVO63+13yFzGnW7Y+QbR0M/r1Ejc
# DATA oQnT9kKh60xvzafIEb6QLi5xPW0bLvnRDrhUjvZkw9uitkaO/zh3yUY0DN4TE/0gdR7ePITGnOSyRaU1muifqin3OxLDFeRfZevK
# DATA Upik/Etdg60JZwFVQVDKl3KU9bJ2nknO6sbCTMdLD1z29WR1MdA0atm6Dxt31D3QDqFwhgf3M84jCRubFffSBd8NdHrmmdfOTeQa
# DATA /dTRa9JmubhXKt6MI8x0bJl86ESXubov/OxyUlqslJNLSWk1qYrgB8/LwUSTLaVkB1fOjOH0wzaDIaTi6VIxg9GOKcpPJvA0WnBd
# DATA lRxs53H7iBBJpY7ayAJ3bqQec6swlNGjiZNZweeNEEhZKgu6anbD7HVcKERMTUtkfZa6LkNdZaiiWrofPC6/QS/eaLRPOldXP2iP
# DATA Tq6uwkO6J448UCYzOwp5VIPkG31RxcJaDV766z8ZMhBxyVTuZsM1z+3Uf6X06PhgVOsOTB6pOnt16V/hXpNroyUA6sabU7NTumkz
# DATA UEKpaPobNuYjYSBxaTF0t0MXtgXPZ+bMeJxpHzT6ozocDR6eej+rLNSPbAc1y70tdHUzHm7s9HYe7EaDJja3Vw06WFA06nyOGHEH
# DATA HMuz3cGUobqjrhtk+HYRW6f5dwTjY6gQtBQbTknU5UpvrraR5qLwFf3rmsXsYpE+xDpWifY2WtJrCu8p4GicXjp9O7cPjS1S84gx
# DATA Qwf+wTIoZ3aRSZRj0s7RQc+/AXMf0oA5JRM7Lb/lerKADvJmqewknW5ZcLThTevWa2fqaJl83sXf6fbVVW3QPzTHbXVAkEQM22s1
# DATA EqCMXCSUe7oDvFYi6J7oeTaKXN2TyDt7CuOQDXIljN4XcAzj1/+wavarzJKfsco6olxF4BXuoArjWeRyoR3K3mG+H6A/dsWu23Vp
# DATA A5glOgUTE/tQl0o1Y2Ko+bDb76M9OrqlhLSbaXUIu1zwc9xcBYOUOK/dGH6D6tnePKPVb+aLi7XX2I+Fh4KF8fD4mQI7tt8UQiuX
# DATA imN7bfcQ9bSsrkAZBogrjBkeVOz0ujv7Rs9N6AOP3b7iz0MtHrXciDisz7VhClstR3bRxXfS9CPD/fOjrObcOYfsy8b02smYaGk0
# DATA O+gJ3otkxJOsgL6rrfGg5Q+58K24X65wSzYXAWOtsTtCTelxcicOPO51pKy3Zd89NFKfKRsJaUrUzlAR4t7uiCcw85bU35hnsgsa
# DATA 7qxs8NaAu1w4rIZ0/TxkSueIr5hru8Y64Ezshfal1xfqfY+Osb0Gg9ERJSox+6vGUpgL6jJ9q+u6uxFBXb0sh27v/hG50PHgkM+K
# DATA QSs7hg3Ur4ibvBLKkfg5E1MKh1EJuJCQmUoddBTOiCMgKE/IpfIR8H2shHAZxFI4qErA2YTMmtue651AMftfUIvESxVFvfIMeftC
# DATA exrM0qjIvwFOl6rB93lVz1+XsYRBUqN2F1bkLjf7LrdKWMri+uriydg+2iqbPWZt++/saNyIu7o+ou94CuDDijgnkXFJveWd4rkb
# DATA KAhj2wCsvYx8G4tGYNLTVTGGmphKaqo1JmYcqf/ZTSO4WOZbrQtGompXqbpoSgLTeezgXV8M3rcQU76twibjWtMoaoF4wDNswTeA
# DATA SpB6DhwXQl/gzgVYHlE/C40X1OuVPPeewMthJqw+uucEMazPf4GRbCqZvMGY5TcWCpMx+MhmK0JT8BxLGhfCJLVN6ZTc5Zv00yQU
# DATA RoRpYFBvFSnHSe3YXDDJ4b7aP02y9qjXJR5LaHHOd3TW7ljVDQjtcQgyfHssCI5dqLx7ksFXJ8gd58ftzuCBizdbC2EWXL/R+n+k
# DATA 12h9hs+o7vN/SpfROfacHoA4jZpF8HxG6zGPUReW1IYmERdS9zTUVICwW1cjArvrwhvE3LQaAXSDESvsgyQ+yYM+yGA9P8NDbGs4
# DATA 2gL1odsfU19xj3j5w/oTJsCE4o0XtQepxE4rVq4DFZeiiTLGo0hA7u+0n6AVVP21k6vtl/zsYrtCj++FkV6EoEcM3S7DEEkMZfku
# DATA TgF4UBei6xQbPMU7JEQSsovaj01hU0Gs1r8kcIRc73gJKgJYDCDmagZ4KK4bUhTVibfO1xYmTjF8yhQgCDcC8Ik7AJ/3a0ThIRz2
# DATA LuoJQRR6agkPT8QS2I0EFzYVS/TmNxYt4zVXMietSCltwVZwTTFe2fTVT/wcw2jSnlGX6OQpjKYXyh8yJXeI51GunPimkLTrBP7F
# DATA eePg/vscnv5exc99zTyYB6RJjwxSrpP0w/cY7neyhxXNCWZkGmxrhOqZsDmxbDivJ9cuYQ4c+s8Ux3ADG0Uu30+f/1TlgP2UxwoP
# DATA 3PS15IKDxpsISo7KndFwe1lJVDqKRhKmzJAMdTgJWPKELSqLg6uLi+eFA/dQO6BPSiVKKN7elNig3pWEvSmagQN+OeJHHM2pUVHp
# DATA qYpTTdgRL7TkWr8BNdlOE2qbznZNORTXE6nwfJorhc2JttS9ZADp+F6yMoESfjqwu00nVcZMmqccuGJmDfKitCwBDUMULCNFI+bI
# DATA h/ZSHT8nf/FWcKLFCrwpDS+/rkkySGfIzecJ0poE03udKqmU0cjbI1Q2Us5URnOnSq26cPZryTolEENmAT7LCfSdPMF6HYG0HiJg
# DATA BzUiHAV5dI9rcZj1kN+a5d1un4U4HyoI2n8WicuXtnxeVSH+l4MSIdT//P75mpf6s/knxb3+rRBjSf+1Tv/AbnPSpjuJr+wTFq/W
# DATA PXcWIUClmJLD+2MPRMhiW2yYAtJoMIyBOyxWaXW6OUm/JQvb3tJtaoIimPaK28XNbKPZa3tB3LxgxXRFbAjCT842IWiVv+cGeiHL
# DATA g6ZJ3KgoV6RMcMX/S5ghnCBOPS90CRWT+SePfAdS2wuDglvxY5PYvohf/oXWulBXW3iWSvJDboDB6H0GrXaVhfObT2pSBWr4DIJT
# DATA VCMoJR11oO6A9CCtpwW+/FbW+4RmjmGVnhYm+SrkmKpVc80VIKDigz1t5pYHwpfOOS98GbT4zvShrSp+w3i0Smoy6snQmkI/0zhR
# DATA X0dlyY8tIGoOXCn7ir7pycqdKSZoXgds9kliqQBnT3FElcK4GnFI3vlyOct4C+Ay1FHUr2103LhOSSmCwsHaVWPKCVPX9YA/t6GN
# DATA Uej8kM7zz6zAGUkA4WlDSTfp9JhbaL29/v3IMfif8YafsKoZc9tykyBG2vU4moEzggo6aQssgM0GWVQ74ANlZ7J/MtPQhiIrHkyA
# DATA 56YsmLeOK0Aj0U53Rhhkt2T+ezfd6AAT5lbsyN8NODJcxx5x/eNR20IK2N07n5L9uuHe8SjZdzcHIw67GcIfBoCJ3N8372wRRPQy
# DATA /C91/VypArkJoQv9HM7ZiXaWil+J4sjquEhVXHADRhhJU+2JGAUosdnNP+n+FFD2C92Clr+JoKMU+5t4SOxhvNRckIaF4OlCjFJP
# DATA 6GB2WPswxqCuYt4wIhaj9yH+PCsdzDeT5dkT13CJXzkO8kX+GK4fxnkxMNtUOLZSjJwyvFew3fBxwC6XpjiAll8UeMujxREQw7B3
# DATA sS+moRoG7kovilQZxUH7hnAq/6P8f18UdlRnanEZ3DDnNutjv0APA20m/NWzX1cSwViLqj0deKdvADpQfJfpoLtOW0X4e0bkGmjP
# DATA yoLzVaLa58Trs1zAtet61SlvHltfWrIqfK/pXWGfCALQJY/Tsf7csgsFW0Wx8YzJZ7rSeIHDOBPQ9ALHP375M8z31J1u/Fam8KqO
# DATA ImI0GAMjxH6LcMgaqopd+MEBy/AHm1wtzowEDHkhH5wX171rMSNEI1EYR2ZFPi1mWMox/U2IZx05LFFwzJmRy7tk+65Z4THNFEkf
# DATA Osk0UY9gxlRQci/aoI3YFKkd1Vl6IUhUYxv8IZ3oMRPZeKf3LjBAZb/DhVMDYrcMWeeK8dLQ/VG3s1px4YSg4pjiisy38uUF5/7s
# DATA 0iV4VEkuXdI1nIcp1SvOcXQQtODrEvR12CM//2O4QpjlwL9auN9cVjU3XKoqi7bhAZ6sknqirJ95/oATjjP6Xl5j7LLj7GFpZbm8
# DATA oJMiEN8Vw+vzvoAtvnlne+e7W+vbrc217e337mzdJM0/N+RFT1iF726vb1EQhXVb6pc333Rf+bV44IKH1j3bqNfVj8aZ6sb53xjq
# DATA 3dlvXFldWa4X1/6drTu3d1rrt2+2bt55Z20Dw/fT4/F4mEPduNXMiqSba7fXb5li+o1f5fbdN1ubd9+8tXHDFHY4rMmol5ecVTUr
# DATA j0dr91oDpay33tu4CT1be/PWOvRu/Ttrd2/h0gD7McnCgbyzvrO1ccPMdbtz0iUnE/UCVyy6ssur5aC299bffOvOnbdlQ7TeWl+7
# DATA SdVG94Vo6uGgYuSibGbNQrtHlDdcyD0P2+NxNupTAN4PcOJHWY3gqTM8+WWKmmvWLr2Sugydyhspn1eoF2iNrL3jkVHpHn4y2Tfl
# DATA JbFfq5EEBEZVdthrH+VNqnJKYluq/3KTAFahhpBcXaZXNnHAT4QYEAIE0gKeYIr43M+UZx7/UNKyvHIDICkxkoJ/9XMl4e+X03uj
# DATA e33EfX35Qv5+BFiqFR7X0b1H0kSJUtTcsJJdyoZkR6B2/INtjMLSOTadYfsULdowODRD1PBvtGrl2dXV2v7VVbGyqWlReFAcaeR4
# DATA UEeywknddNO+X3bhc+Td7vvCMIiHVvtGNhpvZid4cn74YLw52Qe6/bZA1UNPrNf4E97gLx9Jl91h38V1Zy9Yx+hQMi8qyc7pkP8M
# DATA VsWe2M9Q5ScOkARerHIvPqLMAqwSNMhyjxBKBiFjPyJP44+fPSVlNettCcLpaTzhqezMw5c1Y9M84/12fq9vOtRMzwTRFfb0y7CH
# DATA t9dvfWd7Z33tVuutnZ3NbfoSlvS11dWVBapq7cY7UN/azlvwNK3fb4/qve5+XUuy9fbBSVZ9kO2PBoNxunD7uxu3v9e6vQbfvLW2
# DATA Td+QQXJEOvWcjJ+t/QmI/WL9vrK0fB12N5wv6zyR+IZ2HJDdOiU3whVB1HARq9kB/DNK03QB9tBuUt1OIr0bTfp1qq2WDw7eT/au
# DATA o82Q4U/wAVDE5iuvlOB+T+ooR9T72bg+6Xcf6kP6EpuADpP0v+VIIF5+5RX58OXkgwSupmFSXf8RzAy1slvbw7evvJJaDVHnT5Jq
# DATA dXYHRde9AP8/e5gdJHVx5yK2jHwka/lxQuWT6hHCgmYnAxAsDg+vpwswFXv2LOLKtCiteMkHotFauVHJc35GHzVnSZGCg1QO//W2
# DATA Az4eDVIDiYMIGYyII98Gzcrz0OU6aFVNv/wO0D9K6kWQlcj6gowncZr5KTmAoMfHI5TTYz7SeB6qi0uagipINKn/5H2snlwYFgev
# DATA XrlSSagrbir1k2zcRug7GLH6jl0d1PjgPMCFNioNUPUL1C5j6GGSjNXH6BaBuMUvgaBJAjgW4mmwi2jPicXl5XkHLQoFtK498sYP
# DATA D2bMwMExNFmiwSsj54N2d8xbgFixkoqC7Z5kg8m4ubwoHcPr0I7hdDJqE7oG8BnvEN4R68bgWui0eyCiWkppqkS7YOIFK2pqVQHr
# DATA qi2IaK+NrHeIPsU9KkcNxahhQYOxoq7dE0tHgZdCAcDq+E16ojF74NbqHqIAkk3JU0iIIlAyr6MvwcExVFAbwu2mdfumluAkYVcX
# DATA k287ZTwPpW83k6WVpcVXl+c+SrarUniP8c7arhr0MB3nS1lVUDdj9cb4vogKP2sfCkOoco9X8X9vrsPlk9xY39rZ+M7GjbWddXpa
# DATA u/QG/QuSQvAuragmifPcdtYPmwkG/JtwOMFgRFNnGQmVGevhUGk/8B6Ei6AmTk153qttrr/TwmG3xgMQGrbo7xJ2AgSLcrnW6R5l
# DATA uZoC6jWxxfgl3Ofo0yDgPi15CbcaOQ8gkbems+zUUBPUMWKVkw+4vnfXtza+8/3W964svgakHqYMNvmNt0Aecr4EKaV7MjmxMpDj
# DATA tzu3tiWKCP+8v9RalgCZdgf2HG5iJAY1uLUGY3T5LeH9IvSBqcsxWpCZQCAZDIp/W1fmhlgJr43aBPx4t+GhrI5jDjoIjyGcgJpG
# DATA GF8ffZEG/VIpXVp+tbYI/28p1Zy9IWcwA6VlxO94WKotVXS3qn6XMaN4Owfe8kGBnw12Qk3rg1F72OIeleALtmEA/6SIRlMLnFgn
# DATA MHOTUZHyw9wxzl7jT5AODrNsRNtsv9tvj2AXDEYnwqDr/YbXjtq4xc24mUEYmPZDdCp2IALRKQND6H6icjrZaL+wXapMLijnx0dp
# DATA ubA1NYQ8w1uhVzpMv7u+A0QQT2J9qbaEAtNbME2N5EzN1jk+u6GXtpEc9NDPCiUr+D9MfEniSrk8bSaXFxeRGHZJcc5dACJ8vwRM
# DATA rDJylHeX9nCPri4uTp8tvkwYvMiRDLWkKjLHnW0ROGzhYwN9MH3pw0hmee64Y7o3ER0G3KJ5L8uGpdqyCSJyC/KCuuTNziMvq/kh
# DATA Qfz/IbHAh7/inMQo4GCA386NTfKLQr699kNgYwkgCQhThZsslyXpyx8lIQAS2Z+rtC8hxUWzyO846xeyK8TuVtkWpDgRJUKgLbJk
# DATA dEF5F52/oE1xs7qE50vYgNb4YEi7n/zNhN9o9QaDIXqScehgJUHGpoWWIbx+nXjCWXq9cS9vtTudUZbn7MuSoqTRmC21AF1NyJbV
# DATA Ql3l4GDQM5F4ekDxhDWuAkIXduTvyGCZm5ZvZ7FFeqscUsgorlZyFvvkXPltB84wlgFMxcT9hFiJL/3b9WvH2uVMqVI4Qz8WiWgv
# DATA NpQIjFMIm+8w3W3AteA8ddjDYB5Q1HCmWIfWOtvGOoRul4RZPDQXSaNgaqgvep/0CPYPxWc5MIcp5x+ix2fSwPl1FEnx8pMH5BRr
# DATA d0CFpzJncIGa9Td8/czZECu/tUZQ7X+TcqeGJACk5NQqfzRpk7L7EARYZY9/Bd/g1WMIeDk5O1OC6+ry0vXkXDtNQHE8lfzNP1xK
# DATA fnBmd+Qc2nuj1GCn2fIbr8QqQjUCc+l8sGl+tJBmH3nHbyDcGoYRgXNzbXFKAhWSriQe9qlW3z1KKDPKE0xg6GQRkqjZnwuHzcdC
# DATA 3bPWkWhPxseDUXd8as0/sbS6V6urK2z2OUzN7OpDkVoSi56LEa4N7wSYvAVrw6iTdm3R3zF2KTp2BUWEvyHFdE6qDFtFsbq6en0B
# DATA FmhhRuux5pz6aR7MeAvbPjN78pyqHLD1J/mH5Af1e7UHWa9XJWwo1nyBsNXrZf2jrO7idL+iesoWdCDMZ67+RHrgHM/TYUa65Tqc
# DATA lm7fKtDN2/sYAsGCG/TUejlGxo0cG1+ZjLpJc3VxlV/K+dADqFv7fmXxWqKsJWd6y5y/Msp+NMlQ3zDq0rnAmTdngyEPPRXfZbNR
# DATA LifuPjkLCQ/NKdA6fZXlCckJtWX5d0VWBoqMMvLGPQZyC7zr+5ke9owtA2fa2zJnfgcK9oS/+NgLWwSP3NVQsyt1m/5bX7bQrFDw
# DATA 9XDUvQ+v3W9nTA+u3fLM+cBtV5/kozpM3yhjlqJ+PD7p8XtY9wEF85hPMmQpW4R/D/soqcN/atYHnU7rGKQcmNTvVW+w5FxFPXj1
# DATA DpvDgAPJ+93Dw6Tde9A+zYOvthDHcZSNqpuDXvfgFBWQ3YOxBBhVHxxn/erBaJDn8sSpRu/jH/xDUn+IE4BO/HX7nB30uoghAgJZ
# DATA a3/QOWXtxaI5Kkej4UGL1QkswsE5WMy99yhUTHuP3DX9BUdnGgNHXSQGLn4cYRT37tVKb7xkkRS6mjpZ/xTDL6/HT7B33vE/dT71
# DATA cmDxvC4ssNFzY/Pdq63b6zvv3dl6G+803cVWd3j/aitD22qe2oVv3Ln9nY3vomGZ2k47sDvJ6TTdH3U7jMqX9YkcQRWr8EIYY+sp
# DATA Zl8nRtquojUYUvarM9v1r5+N0SWmxnXXjuCowIqTLlNVlPbb4/RcqtLAP2euPx2Wrcpo4JMl/MDNeEXjFXlA+Z3axn1MWYX971SU
# DATA v64ddjGHZ6kMxXL0tAGX1Vv2iyyAblWFAhw5Zhw2Nu9fbXByNQ5zULakp5wlmVJXSxIXyT+gva3Z8cxzAYUeRLYJOqBKR6yYWVRu
# DATA cwSEerkbfrvnAVYNhspbVH3P6ld7R0SSz5ZipXHjyRbkvE3ygxzRnPL29tQIRwbU0v7flG+vmm9xL0eKPkTust3jEbjvKP8zvYs1
# DATA 6Y1vtruovb158EtprGKZ78DDduYxq/Ax47rxrz+hdj2FQIhzYCcwFpm9Lydq6ejP6MyoaCFKme3MkspRJQUuJ2kLdQrhJuRsVbOL
# DATA RUMd5Iw9pWQgPONVOT9PZ4uvtj6rIKL9iQ7RLcLsi6XH0OkNi9Jj4Kn5JnyQZyO5Oa3KVqCd5fsvk0sakdgip1mefLsOTxryJCGe
# DATA Z0tphEhGBWEn4if/hLRSaIl//mMBoCKIqlkutCBKttGj1Mf61XS9XJA9W30YdRG0amV/SJIhLT9IVcAhj/orS+g0NUFV58WtpHIj
# DATA pdzWuR8yFO25dxtd5EYSI2OYRNcE8blTF90i+Wl+MA6BluVxcIVEXDe5ZKGfpmmAMplTlHqYyFzltJDSgRsterJ4Ab2wP+4R+b5H
# DATA gW73arXL92pKnhPSS35SpFMajxQGPlLJxTSmQQ5ds6Q7yjerPO148QmSlZAMSHr0oXc55YnzEw9rX3SFCGRnPAqOku6vYgasbR26
# DATA k1mziUcAwx0Dyh1XrAdHNmRCzs4Jckj1I7dgD2nZ5U3McbmrdCrOJaiewyIuhl+pa7bo66MHrekVhGdSlUc8rDFte135t5PFSOZg
# DATA vw/mw6B3UEF8Zi9w1n9v+lMYg6eu0xhvxNOzayYWfXXRwLZU0TVP+cyeUetLf6hhDWpDsiO6Xqcp29IQ0uicqXvBEQLUJ0YGCNqP
# DATA 8dQE4aGG1UgW0VXEGig8OV9wnKIjTL04Uqt2ZlzroZekPrEYTBBhphYi+zbeWHRHMSeFyZ5hWz0iAwBZj0g5ClzUR2xrIshAQnBR
# DATA N3mMZIW5b3bNPY3TqTq2UHTnxFYvHHTFkwYDKbpsha9OF7S0+xJeIc50xb8rFTAhwu0R0bWC30L2scb+vM5toUc9bY1lbZ2Omw6o
# DATA fcaCccNLz82RKB7L5DjchyI7JnbpdY+Ox0o0qMh11UL1VlOC4cl5D56TAx9+V8ceYGAGu8gR4IMqnI0PxLGuzm8FWEmmAjswmIyH
# DATA k3GpPTqaYMiAHQge+BFIABKH48mP2mjSN18jwNkQRpm1uF6xMqKqV/0pLgVLVyxXZd8AbFW/w+XXHw4xY/gM3sycKrTK/tzlmPmg
# DATA oYiku4sOJy5EnoyJVgrt5N9geyoxjrSZjzswzhoqCoel8oJeIN4DJZKzD9sYIY1cVJC41doqST3RpeFvKO7zvi7m55QxxiNsuS0a
# DATA mmkI5M+auJWHY9TQROzd5I5S+MlwoKnDPipWUfCpVLtII9J2j4En5dopRzVKEY6Q0j/+mG34z55cVyNjrs/Jn2lE2QftUYf1Q9Jj
# DATA 1bp5pw48LCgZwC2/cTlvu2l3SM69P6T/kl6CilMs4PHggT0c5dmn69ulv2gi+C+kfPyS0qRMlPdfJ7svTpbWQ8p9BtVPEIgwF4dA
# DATA /cvBkeBKC9Vz9uQVbRYZBFdlKQS8jlvWRr20TX63S8PY8zdxcXbZWuNvqpgPaekKprTS9b24YPf7hO7mj8lD4x+Rt3v+UXRgSlMw
# DATA 51Yu6lDBTg07AdM+pRvWmmt/ijIfmFEbZuY13hrWnmaFG4to4RjaB0inW/AtD2A5LZ7RrbUq5VH98PlPCfX3Y1/B0c9Y20fSYi2k
# DATA Jbqx5rIRwD5LbtJ1ZvV5vkObiI99JRFvPpoGOIZ8PaYWvBeexyo6iLWRf03PzmrbZHWqibvf+TmigZWWr1WQQV0sB6FJfsS83YiE
# DATA JgftwZEfjbneSrKygoK4TcSsXF5qv//g/hule53L5Xs1+x+oTSiMDDjML8F1YYYbN4MbPa8dwaYZIreEvl0yV0WrXKV80qw79JdX
# DATA 1mkdTXFZsnztMvoyKTCp5drKSm3pslHOW7xL7F4S73+HkNqfWFeLM1xhelgjOLw6xhOYs7abtOTF21e6rz8KTuT15Pbajuy53+I+
# DATA R5UAeW8xBwC/FEtGTNeU7Rnp7CEwOw/gWqmq/E5Mo/uHMoT4uS0ejvowkfoCbePnagjw8ImrCHmi4csvdOjEQSyKNDVFWa2/xXtO
# DATA X5bmAAlPjX/28shZvY327XPEoCetFrqp5hbolGihqYGozSd2VUdb7/Zz9BVNOecDXNE2lIMGX3E1+wXZToqMR2JrnsNwdJMNRzPM
# DATA Resk/eGOcC0+s41F+kvfzhQW3ZhqELpIBhb58QLVqGWiagr22P+XDUpTOJlCk4Bj4mF/1ScUp/cYjy4Vf4o3tobjeAFg5euJU71F
# DATA GLTtQaW9YKB6xCdUArCfUQ6n2OT+jGc1oykRQAuMEkJDigjmwJZPxgOcPb5jB4eHaYGhmUghcnxfkqcIXKF9NQvwFYU2EjX8BPkQ
# DATA DG/82Mac/4yc3CKRih6MUAxcWEJcnMzSleTS9ORbu3tlK9aHxoyXAw6wEUpe87kEiGuDj9EdjYaNaCzi371AP7RXcqQ6pSa4YWc5
# DATA iLiMazWCDlytJG9np+xEjrEE5PvjuDeaSeynsTjZsEl06i5lXKVrgcm4xfATgbE2svVPYZN9SmYGPZPXk2Kk8/iJYmRXnSaT57yd
# DATA c5zKN9LH1Aa8749L0hwy7ckanJ/GdDg8NjB7dsnnP0OHWQ7jOSVlCHQx2EVxnxQmKYdA3o5LMaBRbUrXSGs6xCTV0S7NdGVxcZHN
# DATA 7g9Pmxp5iWL82MudSvtQFwU4bd5jcsSHFpaoBToLQPpbhICg/O05IFg/5ZNAD8n5lgIwU+2MndrvuPrV1RX1tNvfH0z6HXlxjd9c
# DATA sj/xvf11LGPc5b976HXFkFm7S3b8Yjw0E/fvY9kZEkJnqK8bWmaHYjrtO877JTfrK0P6kHnI6e5LzRmd+zV5E1GMOud+sHyQSeuO
# DATA aSE8t+Q5rwbflI9ZJ2YP1VmMP+dQo/7Y39RQCgGX3D57sa/aSmAdv8iKFXYpEqlosjN9RunTnrBW5c/SXdM1jVazS3EosURNEgPl
# DATA n9/IyQ2z4mBGJ26CUzqtRN3uJTbl+c+Stc2NirM+TxEdg1FNHyXfG7VPDXDDV5LISYJSCLbBgiadfgqj6AoFWeDmDKERmdTkL7BE
# DATA a70fnYNpL36ig54j/Q+P1rXFqb01nYWC83SsIOZhzo3GG75w4+mRcaoFC3FldgzTX3jya8mzf/aTLTm+YxLXgTtVH8eale3LvSsj
# DATA ab59RGCVe4VaxUxrIPS11m6+s3HbxX2Zj96Z/C0RBt+AYwc4Dx7edTHedjFwTm9wdMQ6iTPLNxn1EwyhjDLNUGHfnoEM8bCKbuBY
# DATA aGWR4F/wERWFR1dS8bFGveBApToHGjZCD6l00u+hdJiPB8Nh1iHtCjePqUf5rwCBqdBFWeVXEETKjg0lfB5UM+l1T7riMN0fSH/P
# DATA 0nxwiD1bWly9duXVq9Ch4/aoYx6cn5/PhxAN8oVyduKhCxfYFF4w699n7HlC3DZLWk8wVvZ+Wt6L6ncpnLO568S7SWBRgzjJ+Gf3
# DATA B73JCWYMEPTNKgdAs2s9OtMbUE5G9c8bdVjlOoyiLg8Kau5kGICXtwb9pg0a2dkXT/R+h8DxKK28ZKE9hgM6Pj5Nzx08SQYDnf3R
# DATA ebQb/PrgOAPW8iwdww5D9OX0xjs3q9tvrd+6RUrwyaiXVA/zbYruaNTr6PffQ6Ycp26pznVQzg2yCcCckK/7Iin8xIJMmzpnKMzx
# DATA qEsoz1eZAx2NW8Ns1B10+CzkNjBmSFMCVErEWBpiwB9jF6aagFg2KMQiQQio+NbSAHCNpddqyPK/4CZjz47jE4rvaKZXlpZP9rk2
# DATA BfEHc7zzdzjMuzs3cB3N/lI9NFEbFvrrlObmWcDhUaubo9L9NKneTV555czB0TtPqh3n4c03z4PFXJm1lsuL52UnQi8vmGs+MXJw
# DATA Gq/VlmvL1XZv2O1nf8NAAI12trjavrK4vJJd6xx0Dg6vtrPs1dUrq8sH7ZVr2VJ2BejJa/vtzrVr17JX95cP91977WB5ZXn/avvq
# DATA yv7yEprK5j23RRMr1hjre7IpifEHjh3+xb84khZNKwzhxU+Blp9kJ7BnqkOKKOJ3GRzJsTYiYZAO9wt/e12TfyhOxy8Op4UujFdf
# DATA fZVfIXXDvxYLB1S8TQy0cPWgR0C31XyO/gzxsvnTdomFQG6RQCgFU+qQOCKK6oBEiR/962jcQzHf89y13zMDVwyhWPwlxdiqKHb/
# DATA ReB8Fvm0qVgKdIwKXiOk8LXFCobGnhciOive0BYc2DjOzq9fCPuk8d5iYgM91PwdQ7o5/NdT5hXTKN5vvmsjHAfO+ntxWhCuUbh7
# DATA mWtpnl26xN/uKj6G9l5h2EAjFjMQuQKnUHr7e0X1kTM85BxCzvvYuYuxHMEKI/exFD22cQbhxS766aefpBlCrkvj1CM9zNCI/bJc
# DATA /2Y82Pe6CikSPuDlcg0R5kqj5uvKVyp72B2XRrXB+28sNpbK5doB2cRLZa8EvCqiXw6VuTKLyiwtRxiLZZexkBsCaQ8eccwd5eXW
# DATA VQTHIpCGWmvm7txzSHvITrisj2wUnBV+W3Aq+G1juba0VHtNrsaAi/junZvrb979Lg7sZNIbd9GujjAhi8hVyM5Lr2EAOvYWyEeD
# DATA lYrqz/qkM5zGVsS54OCM3MCucoYYwt0jF0bqf12/QjC+isxIFSe1Ucf/mmfik1nnf21rhNW4SuR1ZlVEGb+8avwsYDpA8owDtUzW
# DATA k8TOHKb+xLXmBjFvHP9lOTFjmhKGSFFLGFl11snv7lnuIJSewzrFkaTBTiE6knPLRHZgUjPFW+vFeVjhpZsOH601MUaylzFWpmwO
# DATA YB7UtohGIqeVJPgGhNfc+WhwVM8nQ1wdQtKPdTmk3GiPquM8KO4r1g0hewVfHwxGmU7REPsc19EttRdnbUgZimsY20d7gbLL157S
# DATA XcCwPdb7cigFqX27p8BdgpERFF/xkox7OZ7VogveAjMqolz0trFUW1kC4mVIV2x/Lkxju2Ngq9N2GmMSsWe1oUMMK0D+ap26+N1R
# DATA IaJI00nfC87dRWudfUQuWOGDBw9UhTF8BezjXiQmwleyRgLRovsgsuuKIV59GDFNS+0aX5Rwn/85smSZvs7OkxUkygq3ZSSnOvKQ
# DATA Xiot/OVX7afKosxHkTxZPInCwwlCZ8OmI37FpEzRBW0cnmjWEbYuS/aTh6c8Fw9Pw+5y/q1Goowl6eBBP+tYPSV3CrVY5TmVgeJY
# DATA YHPNd0e9PEwxNBUA/0JioZ009MxpeZPCjsXlwX3DYw+Y+2mH16lgBwFS7iLELu/DCfxZw/+slsplLyIrmsxcHb6pUlg5wnU447UB
# DATA bpuuJYPNXQq8tsnab8cgVuYiG2wQ80o5ZrIZBp5GbLhY7C0otSWFaAs4znDu/ckG2OnWGMcUq8xj5cLmXVhebD9mi4nl6rCTzOms
# DATA Hna6I0ThKZk4Efmc1C0oxeQIxFnidIh4Fv/2vZ2Wk/ECf2yt39zgvyjNg52oAf9W+RfSMjklSRj3mZsMA8rd3Nhav7GjfgXJLCqx
# DATA bBT40GTFgV9OEhs3B5MCP0ElWqcV0cKwc9IFPckoZYEpaKUHDVystOsNOeJEOgDMDOlekIGWtA19dFntdf8+QzjedmchdLNic3HT
# DATA fIRuNp3SNGBk4sJV9HG75ycgkO7qppVxGqaEGyParEczBZWzYA7EtQ+VAi1gNVCebnn5ktwkiLnKd9yI+cuhrTtKmyTdYGSimzN3
# DATA gRUPIJ1w8+o1QhfeF8mfaDlAXyiHojL1X8BL1veV09nDVCBsFHAjGgx7ADSOclcU5FBTqdV9bI6pSdXmzp2FiGwY4+en+ql4CXbO
# DATA 9SF2ErQHXMaZTUPOF4pRBVS6rGiIfncWheWLQSXt0jNoSKIaF5fkVmHddFHO/eHE9NmO3ioKO6SSJnHZS81k6kVdyDYEiR+tyy7s
# DATA IPYjUrp8QZgC1jLrxOImeOCXHIvwR4lF+JJciT+MRj5T8CGNHUWTRAceKvfiE8rRYO+4/QxWHuht+3CM/GS71xs8CJ3wFAB0jITY
# DATA MFmDXgfF0AfetuZGyo5yrUQtao+GaS3Y0La8utkDSQMcrL6DVx2rLHCJ+L+06yhMpqDQzjHVjSTSuJ07CTc5zEdjYe4zExyxGZt8
# DATA 3jmLZO6LbUKExugJAsJLTT3J8TP4p06eExNLEiw5g3NSpwNgz4E1yDql3dIJrzQ6LWM4t/zcHkxGB/aDmxkGWxA9t55uvZdKWnCK
# DATA bJMMte9Qc0BByWVcbVyWo3Pavy3dI/7D7GD5bW1enMvRoIc5UNP9br8jui5iSQZ5TRZa+rP+zu21G3e3d1pbd+4QDSc3Bq2LgN4a
# DATA FxlSh3DlOKSUrIS6aFW9Ei91y4WK+yMXnRmZeAnxW8IeUOO0IQDUMwVNLh9w9d9K7mBs2/g4g/8bZXhPKKeWYa/dB1FUVAPS4kn7
# DATA NNnPEAEy69SS9fsZCOwqWaZUSCUpQL693+0RQolkz+M8WHzeSbEFdwbZD5HaErjXeCA0rYvhSQsq4yi7B/Ea/ak5iVWWeqkXc8oY
# DATA NyzVGB3GkN5NTVVOcRkwdFwJEtrN1IeEQJe0VlNVgCkdKb4J9555urJnxzLNTwL46+U9tX9IxgDJYme9xTLLna2N9e0568vpmCo/
# DATA MK56yVOMjbIeHNv7lIGaipsTUFPvWuMBHyiVX92UIU49+LCbt+b61mXunQx10itcW/QxVQ8ooWZOl/4yh5C7Adf3jKm0Sgo3OhDV
# DATA 3Xb1EAGoz1aWMfrarQ0BEKQu5/ESsW/xFdhVC7UXrkV4iumX3rfWLmJCH9CBGHlHIzdipxEIOxm/C6FXXAvfbT6+74j9E+X6N2Gz
# DATA wlqQQfFGe7jW6chfN0cDQgDYHHXvd3sZusntOVeox6EYbo+87sO6vMMEdMa+aBS/3UjOKE9Ke1iuTYbDbESbD6cO4zu6D6Hmtc2W
# DATA SjreHlJrngiEGScCQqNzJcNd4wKU4SJgb/jCkX7hP+ayoV/WVRNJLKxGrPgiqaipq08+AJbf2JjO56cEdhM0lcVtVC/cBtTPw5w5
# DATA d7BDLUpeXDDqnxzyJ6aChuaWkUGOnzKDg1tgOGiQcQGFerEhpBHrF6Ymtaxk0YKhnauB17/120K0hbuW02wRcQlVCFaYjwK1mdsp
# DATA V+Lh9XudSQ13sVWNX0+t3T84jmRDxPgWJxtSMk/2teefSLZKdjUm3xo3LEFUG6ULKiLKc+oc8CrEFhxAI4EdVII+NTJzvIgH8hHs
# DATA Poy0+NSKBlHe1AEY5VP1EGfga5D/bNKqOVNv3DZTKyg5B702Kw4iGgqydPCXyrRkf2qJKqWOYa1DFRflSrdLEJFA4BrrIW6WcXt0
# DATA xJlO+S9b5WoVrY0YBCets32tTus2n/8Ed91UZbUgrUuFh7oXxRyOpRMTVQ0U9a9JqaSZOLnFHVkkABnS88ofl2donxRfjff0w3GJ
# DATA b3KXfdQr7UYzCmdN4J20KvRAwG6obcZPkH64oHSac5P2ZeeL2OXItHYBAtFhVAbeVoKaQt814rxhyT5bZjOqo8rl3NMrWMDyyrN3
# DATA 6iRrbsJ3/sR5pqTIaemBi+rbjkxFKTYXL3kfsiRLfog8A5bCIrbVnToJ0kOcYFnsU2p5pw2QezloOA5yXKhkKohQ/b0wfRGqpKkZ
# DATA 36aylxYCEUft0UYBTG6wWc05iWzbcjFenqVcjZxG3JnMOKu69uJnfOq8obPn8w/h2nqsEpkha8zxY18RBrs/UXwlCNmnK42SGwkv
# DATA Df/H0+d1rWzSODQT2+RdSuNSBtZhGzVrx5mkssVdRCpkfW2QjV7+3k03OuTpOdVST5lZ+Tn+WSaL/5B9AXfFQ8+Q1opmy+MENlQs
# DATA HwwwGyEJ77sRMjflwsPNpGhx06Zz7uJHL5+C0uh4rm4gx3tI9XIG3dbkTbDncDKskRZcyDZaqHMvK8vzGZOVRqJ0TYom87oIRUS/
# DATA Td5DDRmxRdpxK+yqldszFeuK1PqZOqyqzx3URqwLmFI42zmi6XaybdyHO+3RRv9wgDccusbV5LeFr9giO3UGYqhksC2hwbiSYD5P
# DATA kH9tuMXBuI3KNegIZcqVEtC7lklmoWpp7Z+OacYWcemwyhrGiLhw5fIweT1ZWlxevXRpmfYFNQOPriaX1PMYCcAxio5LemKS/KJt
# DATA MOvkpB7L24dZQiFcdm4m/qJW2HNMj4kdMTiHmAgGc448LJwgGlA4n6qgz7CRlx9QBlOxLuk1etSf9Ab9o2+mYVV5UeP5sD3Ks8K2
# DATA JdE6FUo4GwrcLmyfBvmdlMek4zTLddI9GimejMUo8uo5GFuSVEtaQp++rH1S0UcBV6dFy9lc1htkBQ0amI6FXywtwv+kjy+//PKb
# DATA ODEJJ75h3WtvcNQ9gF1Gm4Wl3+TBqEsQS93+eEAbhwAbEELiPnYaupHVoLIFh9skwcu+atUhOSBa2UwWF3ReUXUGB3DKS/jXYP+H
# DATA TTU89hQcfZDSSLtwRpv+ISZoEJkWT32ZqYSrwWumcdiXy81kyUVLbXPqZ9YIUhU1ksFZ5+UrIbiW1+2JxuMafg1Sansf5NjJOGNR
# DATA Na3VUsoG2w6yX5oddLdPB7UfnmoCEEUYJ2yYu5FGUY6lF92chWTFmOjHjNqW6AmDR7K5y1N6pTdxP0ZwsJ6wN1I/52xmNHD70evW
# DATA Lk6qvGeKemCRuYCq6YOUUGCt2w1H6lO3LeYZxPksXWLlaWwabcHN095GBaWpJDnLD9pDpACw1TpRacydMlm8qKnZmsJp8Oh3+5qJ
# DATA N5zasH2KoGkeJZJeRqDA7ElwE8wvLiJCCvKouWCgRNLNz9TqMZ2AM2kNqmj5atzcn9IPvG6PJ+NuDzMevN+a5O2jTK1m7RDtR992
# DATA dujl5Opq0fVroVPB6Tg87B5gri9Mjfc+EVlgs04Y9to70Dbdj8qf6laW64DOK/cqHA1/I5kDLrAhVWZz+PIEzr8Bw1X/+1ay/vCg
# DATA N8mpMCaixgM0HGX3caaTzoS9VdTZz9mrCjlRdYGwW9ZCJLk1drnirCzdBenD/ZSIOwP6NaZuxoNj2AAlWn/rTJC3318ni4OlpSU2
# DATA pSwOri5GEhmw4Y5Z+6KtZ5J/69Lx87bfw6S4lrWoDTJiFy008lkluXrlysrVglzOQm+oluIUzYUr+QBmbDya9HE1OgU5qnlGa7g0
# DATA WYkaipcz01JtkpGpoKzUdwj747gUeZ3XDvPT/kFJlYNJ7A8U6KcGiYIbTDuCDE9jXI+lP1bbxqG98Dd7klvIrWitMV5j6HaCQqgc
# DATA FBSfKOVrVTzOo1jpm7QfsXI0nSPed9N+u7G5Ts+z0ch/LtxP94SwItAk3UazEsGjj0pLGNKpir/f7fWs4jUNnqq9W/k5SYYyyYQH
# DATA BkW0gdDxRQyA4Kfwky6cecXRk1huhev0Dx592GW4BScjXx0lXZKXMSB6Gqq1TTwodUp8br3udNtH/QEc9YOcgUlVYWiKD9fS1ZVr
# DATA q+VaJ6MU6elkfFi9hpFP2JUc2EdO7ptGW8RK/BZ1yIEq96DdHZcUBP6yRT+EVmK81o3BpMec1SEIvswqI7EgHs8eg9E3em+cLEM0
# DATA jYFfEfJt3OSccHfpjXafhA64dHqndLCsu+e6dnawjggQdYpy7yiQOupLKC3pjY5ap14G1GaTH8hJUV7PGDZgjVJ0b9hoz96stLkP
# DATA UNdm7w0L3X84wF0Tv9sKdpb9KlhD8T/ut4f58cA+FKQlhf5P+k03YQLn0+BCzQIaZQOvjT1Vhm+cEA+TtUTwW9S2OGm/D/IiX5gI
# DATA HEM54Jl124d5w+hW2g4/mgC7BHUdZN0hus9IfQeD44yUhWpstWQL5o5An97PsiGzypGV77VP4b9AhgcTSqXCI2HAXFIwY9IIm7ga
# DATA MF01UKW729ursEuxMGHz5pdQh8t0ysH21Z0RYqHRe8WvyFK/bXQEjtbvWWK7EYuuHKfaNsltTfp94oEC49m/a0hzjW7+FapSC9XP
# DATA Xzt2QsFSstSxlC5GdK+fFCEU8SBsz3HPKCo6WKswKUP3tK0Qf6LcIimaWeCjh8JGG7eul2xdrmjvX8yJBKv3bN8WpuAXhDGgQLai
# DATA VlZvjh9NU/CnZiYiMoGWAixnNDtlWtFJdfkMmGL8YFfpImGX05TzQ1ct7rLkU72VjOIXJ18UsgVuNVzfXtSboHBW/0j5HX4+x/QZ
# DATA PU4wiZZzOE5TR7LNWkTTOWcBj+YqqbGGwowt3xIk9zQ3InO/MwQxnSQqFCgm3fyY6GDS3s+R2vWyozalbMYgG7cys53pQmPWqo7w
# DATA KXiZwp8kpQnLkteS2xnm5c4fkC8PUUsQ9tHFw5e3ptz62i5PA2VOwzKqxV4XerH+a5izxjHKP40urmXTuc7OUAjY+RXZywSulpLu
# DATA EqT0hzOQ7uMaPHWKSBmFvlRKH3lJ9tDoqDfYL6WX0rK3Y1GXhxwW5gHo4ZqVAmFWpRVwSBbOW0m90W4fbgaC8rSJnJovhNC0/5g8
# DATA /0fyjvgDOkM8Duf1aezQTFEpaq0GDhrWmvN+WyMUFRxLqEUaRlLf2qYAS9FbOODfTDHz8Y54/Pxnz3+qzIQxxxfaY7QpyFnaJcje
# DATA BNCAPFk8WCw1C1Olc/Qs0j4FMRo7hXqT6dYh02Twn+XPVK4QZ2k5Ko8yBeA6yjQkgCTjqtGN4tgHVdQx8irRb5wzwzwdylJ4cAQ9
# DATA 3QpeQ+VKdzDJsV/WY6BkqFY5DU4UsYbIMZRMzbZPAr+P64j53Zyud1y4JRms+Jd0GR6xYdJV2nWPsnzslWWQr0jpgjxBirW4unpO
# DATA AgVWOf2gezchwekrukewmAyAyYl3gbx+yV6jaPn+VAirxsr9JcJfBtsdnQStyaBASoq3J2S8OryrPxy1CfQr8riqEkWds0yoVo3n
# DATA hzMU08bdn/Q7PcRjnNs10u7VS7O3fh1VIjylhTP6z960PFGT8jXnHWF29qnKNP2YE61ZtxS6cJAvAU6oy+c9e0QpCLCan9AztQwW
# DATA /igCflJFj9EpzSSTl7QHj93EJ04H4xtMnVDZShYdhlODf7V4i3rlmD2eOlX/OleKOWdufqWztcCgKX0DvBD6K5eRvQl1BrZBXtOh
# DATA ZH071yeKlaSPAz6NOJIuJra1FNPoqpwMBw9Q7hvkOcaNIWt10B6xWaKfPbAqYyHBcrpMNif7PWDBiOV5cDyAFpS4qUyH7f5pIroX
# DATA jDqoWRodrqXLkMsW4juyvphIgTauzVgQV2+YieBesVwg7M8kSsdqkPLwNcW9mqL6GqTZpD/Fdx51F5jmKWOTQcO3QFAoE2m5YPpJ
# DATA N4jtVfDXndbWzTu3b30/+YB/Kc5dP7h95zt3bt268567Jccx4qvVpqZJL3Oxr0SxvmSdlv0l6ztI59sCSR+k55JcOoLI3wgkyT8p
# DATA PEgM5sPe4PSEI0mLoqC9b07ao/dJ8E+3VMXJ//Phr4kRUYntjU8/njXFrsEBu9cXUCWBPVIhyUbis9KOFjvN6vSjrklZJ9i2s5uq
# DATA ptgRxl0NFQ9OCbvNHekndsDXyrmMOCF84BMt3q2h/x3fwzS5HBteiG6X19odxgPiA2IOkWWa5nTTZt3qVMhkLik57wREKpb+K2w1
# DATA 9qWgJmPCJ/KrosWHnfXsX8j1DFebU018zC5oYQgxFv4fsAMQN/onSrqxbhf1nd2+n/2NsE0ke5h40TUw98JumtDXAUGyu6GwX/b2
# DATA YrXCdeCmJ4fb6mvyz/vECjic3hiTMT2h5T0n3aN+boXB03xeRltIYod+oTxDnDuro74itZUMuKrP0ZPrHj4/XUS4XkpKVOeQ0iJT
# DATA MjK89mtiRbFaxxmgD+kEi18igtxbN1stUUkB6JaEUl9SVsoPWeGj0Csfhe0iyuUTIOB5Uu21A5AkcXX/IxT8FLkEaFw+obFUEuMv
# DATA SSlOsHOU6ASDQwnqUkKIHtN2wll4kqhscs+e1sIGU96LBn9df4My1VOplHPSPTI7mv0V8UwoPMFyOJb/k9LKfEXA7T/z4g/ICxaq
# DATA DCtkILWwNuzkE96WfiwDbM6wnlF2BOIOyg/xQfNpxSrI1/agEz108DBh9bFCKkiGFGNFtkah9Xi0JrCiVQMKFD/4e5FYLoNEWIlA
# DATA d2rExuqwnecPBqNObfyQgBwt6LCKQvmqMDBXRWaxIsIc/oH4Wm7cl0vc2OcnFBH16dAwWU4wfEAkqR4r6IGZLuE3xGhfdkO4kaKr
# DATA hll8LVSkeFkYM9TEdftHTTGhlR03VCLMvm6FUwmRngGkAzsLOh7w72zcWt/GGQ6YXTNc63KJWEfI6E5manfIbKyV2XCvFd0orhOw
# DATA A+TdU6JJJ3/Ze0oQ7/Y72cMZd87zn1WQ6vw4MS7pmmxR4o0YIU/TPTuBqexh2p6MdKHAVh2LEIgZHeOOaw4culObWjBdk6dMoGhQ
# DATA /NoSYZS10LzQi+9ZDqmZjONwSHHBn3giE00VEnSnJ7yKpgqHrStCvYKzDvP8iOCFHzm8m9kUxMwU1Ft2F7kwjytdp+oup5qZGXOy
# DATA upg2LGghdZ9zAP6ez4fN7l0xTxROKE7Hv7m7CK+0uWdCQDw9NdwReXZ7g7PJ4TsFXkdEQY6yWT3+DV/PtOf/KQI03RBG5iiba09M
# DATA 3xcWorU3MUED824Of4METUT2CjfmcXzmpMsJNuxacHfWA4gXuJprItTKqS7vNlaW3Ztl5hkOY7J4/aPHWRaYd8SkrwASOumsSq0N
# DATA EIzjAss9z36PLyvv9Fidcx11M+rCQ24N0QJ3rhPvavNwf2QNln9XfCKJmj4k7RQNLaGPnqh8gM+ehjyjauXbYY2v19moJZjG1Ut1
# DATA YaNxn1KAj8tbRnMQPntaQW2U1t3xV0+ffc6afZaankS1cmFnkRGS+fjdHPwo43HL7ldC/DTGk5NtE6KHnvZH3AhO5adS8g86DtXJ
# DATA 7xOyub+xBI4nIsE8hr59RnmzcOCcLklECJJEzCyJQKhs+MD2K+1mVHsHbIICH3j+YyULie2d1IaaT7HycgoPo2hFnHuhjWm4F1bl
# DATA ED6anFpy2B6Rs+gR/V1bGx1NsKlNeqM1QXBim60W8OCtVtn6EkX0Vls+KaWDYTZSYUYHxwPUizQFnxUxGokXRmXhQJJhjEftfo4J
# DATA nQkiFHmcqrDb9I39NwOIwi8KJFDJ1dsjYqvJZaQqAetVG5qMwdcJ2Ar/PmL4dSZuKaUZyo+rfJQkS3v38NR64JAshAkNHkryh+C5
# DATA dJ67Nhkeqey+iEjcHVet1PCYmAm16tYjBR5ftVJQo7HK8pqgBkV16j1Wrli2j8VIXHl0TTzd2FBVOmBPVsFr6Xz8pRoHv3UmY4wI
# DATA pXotDSiOWXeVXZlVjMoZIrrLqlUVr3u9qIAKqCwsoFyQpjZjZEZ7O3u8eHEbFozktFY0vl9xZ08If7XwPS988XvZWJwdbGpfMPlF
# DATA PqWmkTg4YRDk6ChvolJ96thgp03rGIenmtUoLGmd6aoTrV1Q3pwbsZY10xk9pV0In1UJfwU+bJNVrZnSpm5xJu6pTRIM9eBPrwMB
# DATA ZasnjCpjtl1R4tU9a4i5lwVxZiuS+UdXgFkeiheBvhMs3uBTSjs7Z7MKLfdFZwgvk6oC/H2BSphmu5ujcNT+QCnf23TyFLk05tyG
# DATA zqd87ufrpctbB11eWpxJhOh6NftNpUROSSkk6Zp0jfx29kpdaKYxpVbxWzStGcFTfPalLP2DpXOD9oK/apojMYChfNUUuF/QRxZ4
# DATA rIlq1ngjXh576zMVpCz2MXqIWIcYtUfp6cuecsr6TJvTfPRyamoDu4yY0Ztrt9dvtTY2373aur2+896drbcVZJMfeB1LNi/IKEIc
# DATA DXZMtFuWZ0nZywFOCcOTDNPL5Q4rzVJUKSVoG9J3kz+YheFqD4fh4clkr7TjT9B7TCGNxxfRYifNIqKbdkuDgeclfzGnVylMR8Od
# DATA B2Xu9OuqJMGaz9Fji+lphFsrqNHPBRKHu/G75q+3ZVRr7/dIWYfIEvNhghHymIG/AlKwduuWixXmGDRVHkUSjRkJxH49NNBn5I7v
# DATA w6/r44JTxv01maGl/9GMSA66gNMJjWtvRhFNT8I5IDsIBkZJIHF000bZYTQ3QWiYbzbR1SKWW3JOauAuojN3ciZPYUdQDIiU4tPV
# DATA H6TTN6ctAZnp5QctfJlxZEbNYGZMrc8XUy602QXOowgITPjEFvA9/L08KAux9bo459RaRZQfKnZg+jBjopd1p0TCQy5INKYKcZYi
# DATA QIrZMSWqmDvsiyyiK7Va6XVzaGzckhctuZLz2CUYUk36IZ+Y23F2EjFTk1puTS7kAe/1UnmeQcW0BNYeLcSznzpEsw8vdvF4ygD7
# DATA rOCLlrxwbuQpi1o0x9M74esfbOsSc9RONy5CByKKAp/GKB+UogNskwRmuwhXRKqbb+fRE2lO+9YKTiPrzyue3crQGfOZif5xP5Wt
# DATA GCagNB0hubocIWAiAbdiG8jG0nZIRuA+P21olWTWCDyHYHaK7vaHk7GDo0MeSA1jfEUxlJ1xG47fI72M85QcIWeI6xTqSzEhVj6/
# DATA om02TWHl5NegUnPtoLmO7NTm5PTOt119kWPWMS1Ur4XnljvgwKhTUasbtBgV6whKv2bY9xHLcMZEubpUay3oeYufX4ikaNVxY9ru
# DATA UaVKs7gFK5VXlIyqpBi4uWeMNdDXTu+hlG5J6Wk9DWkI/ZAvZ3TL6Nd9LqyCmUIIl0kViW3Ni86gJJT0+6yva/qpLmu184OUWlNp
# DATA Q1RKjkjv1+OZrlAAgoFfjzviIe+vrYlWsza29t58wnLhtaitHFO3CJ9cKFaadjI138vJ2vgHw8yHc4uKqBn7JVRcNXwpQ9uWwgRq
# DATA 8SadLpYv0gFlWZmzDyoL95+7GzPXymlr5pJp4jmHzmBm08T0Y5PFLtccD6qT62h+xcqlNrUPkrnPrMEshk3yX+WnBpkA/q6xN1kf
# DATA 5YfSopVLokX0tdWyzpjEFpeDOnW+NRedtM6JMKe4OljhPfOANGNY9hfk0kmJzMOoPd2RmjhC0I/SsKJyrTqbTX9muspBsi7G0HXr
# DATA vQ6Gu3IloohUuU3xZymkAG5mPU19Y+nsjB3B5AyYJZGZj3Tau6bXgHpeSZzcfFYx53k50APNyusHYi/l/KFyD7J9tIOXhv7NAdPp
# DATA OGjal0fRpmf7cnhfqouG3pfmYiB0xlH7cpxKsDk9pjUFTsEiohZeobEXdjN0u+hkAxWGnNWN9gf2u8jeie4z+6GdsLESSZNYvF/C
# DATA hZ+9af4Md7lbxTqC421i2DjnCp1RzRz8yvUX4xaUj4MVHTEtOVLTzfmh6hSkJwQwj8uVkaSV0wwiVAhT782bgs/GNaDvpmZx4nzl
# DATA U+Xg2ZaOGORdLMsdNBZLaFech6spY45jbM1YHvrSFhODxGUByz03M65U59r+XKX8RDNyQE/rcGD2efYbE+1ALs5/pFjZj9Gl+en0
# DATA DCpBOgB9n86S7NNGsKEl5Vnsso3fJLEPounQ1VdIuBqUsalkuKWwFBN4neK5hX73JftVOWbhaCTdIawNWs9q3aGWArVGFAlOFwif
# DATA hTlSNEmEYxykEQ3MQqrqvQKYcklUigmbwixNRQFkPjMOVPI+W4fuo1aKg8qmYdBzDVbwWbHqg/y1LmCz9RIxK9txw1OQpmxib1g3
# DATA 9Hm4ZOL1Uky1hAJJubVA4rQqmS09LixAuy3aSq0WDb/Vwk3aaskEOFGf7M1n53AN4bwQdY3QuBrTmHR1xv/t+U/h8H7KkVMFrqEz
# DATA 44ioOaBMyNs3kf1nqBILLI2gx7ZP83F2sv6wOy4tOYMomfyzleTt7FT+wiQD8qfOVEs4T3+7fef2TQJy83PWfivZIFUmJW3r9g96
# DATA k47C0aRMbHkj6RNuC40/GWU/ZNgqjuSkoO5Jr5dgA7VvePpqybN/N/Hez3/OoE8CwqPDziouDtTPOF7eosscgeamK3z+M8QrvNBq
# DATA /NX/r/4Hh2u/h1ctnJ7a8PQbaQORVq6urtK/8D//38WrKyv6b3q+tLS4tPpXyeJfYgImGJQFzf/V/5r/e/nll/H8AFFkJwwVLk7h
# DATA 2SrbI+umuwhEO8p6WTtH6DxGJViqLddeW64tLOwcY9yHXZAS/ibjY7geCKJUggoJWLp7hElujrPekGIXjykz+P0M3w4mR8cLVEjL
# DATA 08nOjc0qI3MfZm1EviOuHXEVTB/RuIBPj4GXhN5lGI2E/gadGvQtGxFkQwdu0n28QRG9sT/QTiQH9t1AMOAPs4MJo8kgGiOyoIyM
# DATA u4Do7LNuooBspDuzxnMMd5Hd6fQvRGicmM6DH+b/Aef/1atXlvzzv7y48l/n/y/xv3SSZ8JXp9cXFuAg5OPkLNkcdfOT9o1el7Q4
# DATA /Cs5pyA4Otal9G+G9LB+QGXS8nX59ocPxnYx5EIeZPtsiSvrFrZv3NmkdHt3KLUroYP/fVba5VR5OZ2chsox4ccQ5A0EEgWeVAJ5
# DATA VIa9II5K3ucNiW8oLoAcPlSzhz08nPQZ7mmUTXK8HUujwYOyJAYUvFZ4kvz1X+M/Ncmb6OBr2A1RpFQKpY26Ez8DARMmaG1Mn/aR
# DATA lfrgg8R58Tql1r6JnHq5HHyfH4AskNeArh4hYAVUwnOqnnzwgcOKz/XN5WRJjUqKCmOYu9GODc7K5HRKakKW8bREXyfN16NV0e8y
# DATA zPT5wkIbEVkSPeMgHd7voghS4t1VofRGKjmwWgNUbr9U/8HuYvW1dvVw7+zaeVX/vXpeXdU/VuDFtdfa+3vOE/X30vL5K/XaOMvH
# DATA JWwF5x9zAFkTh7l3BocqNfFLrBnGZEApFubHau6+nawslxGTGnYGrpsABm/0SV5X9xRfMPBdBw5Nt415Cq8rhFbYN7yXpu8ku7zy
# DATA QUZhCl09E562WnvY3cETl9cQR/Fuv/ujCYh7yQO8BxtwvGm858m5NF6vJ1tZPoG2KfVm0qYLu0qimMJxrCiXKmyO9uipyv2H2Uxw
# DATA OAPEvx1l9wcHco8eJqPu0fE4r+ll0x2GbfaSPl/qaVmtME2+P5WixEqIliQHx+3+Uda5roz6xA3oLGIOSAfHd/BQOW1VD5YTa2+a
# DATA GYQFLZhCwufH6UNa1LB6yHsT16ySqFPbMIcW/1PrDx6UMNJsaTG5lKxcvQL/vXZ1le459Iimo9FIdmu1Gh8gCfJ01mYHWahBr5Mc
# DATA jdowHBbLQPKHkQ8HmI0HM2MjcucE2CZYB8Kq1wifNVhbZClUbQNO6d3G3dM+0ECfhGbuLDLyYF3ap+NTlYC+OxI2KLag6u+5iIc1
# DATA j7wSBbOvdBW8d89wzs8rtBJnMnvW5J2fO8ssxBqupBpynKUzWTK480a4bA0ivIiT1cNA17XNDUsr2G3DYr6D1rnD3mAwIgLKW6Gz
# DATA RgnEEHWe0rYv0WLqD6E7BRT+jeQMUVLbaBtpYFqB7DyBDQUFg5bUx2FD5+XkvGK5QSMRqsCZbveOBnBgj09gJG9to/8R7aEpRPY7
# DATA g9EGk6UouUWY6X6HdI025Q0eqgN10Gt3T/LrNmA+dIufIu40rAL7uJgqTFNnuvt4HGQAezAAOAoHCFoIVdUvJWtJp3t4yHjcZK0h
# DATA 3GUgOe/DjjdkFdOH5UDG8CyqLVxLLtWTc8dCKn2Drct/kSMG3+W4F/CFXAHynuhm074HrBuQztef81ayGnXOi6H/U0+OTfoV5ce6
# DATA GvZo9Imx58VhfMo6+VtwOVv16Dva1HYensQZ9zvtVu4AsY81Ng9Qjr/OBJYGiLQCkG+Pju5zxvQm5ptQ88PzwrUjeCecG2BDztxN
# DATA GZnJAXOWaCqaYMKSEvO8b9S4qndZM/pGjdndN2r5sIdyXS1FzPTkjTcwBd3rzeRVPOOh5abTHo4x6zjux5LmjQntrT0c1knlzkPM
# DATA 64qxlo+qw6O0XOPebB6VS2dRswUMos9wl9u0MRt6nuAirN1c21l7c217vXV361YFJPyHjWS5MqOeHYaQf6fbA964AaSntYjA391O
# DATA L/NerfCroL5zpEr5wXF20uaRQ+ulom6Va3mG2NSb7VEbthQDbNC3sLQwvSlFdh8gTXNbQgqKKelgtwM3EAG+oaZteaYka21vVUVj
# DATA XBhBnwO5KQ5qwPB0kcx0/54ZHWSRkBVh8pbY40rDA1EuybNphNieJ+O0sn33ze0bWxubOxt3brd27ry9frt19+7GTbf42uamOLZU
# DATA ghQdU6rbWr8LXaZKjQK0hhxFiTkuOEdebhHW1fNbCaa3PqUpVQeQjhlQ11rGU1kEwv3sc3xEiJ7oc6JRUX5i4SCRQe0Lyi1ucEYC
# DATA zJS41vhXz35NNrk4WqiPcFWjuDs1dw+74xvkIZIswbVkjVSQI2WsQohfIYdLOk4llnb4hOPVPuCkeGdmC1Riu6Gi5OTz6wt/Af1P
# DATA y5z+P6sqeLr+Z+nK1VVf/7uy/Op/6X/+UvrfTeKjzNorr3DKS4RqVji3JFEE6hNHyso6IIFR8kqxAiGlvLqqfqEiSP09yBcocwD6
# DATA vvW6+8pshL4kqsgoU3+h+U//rRPIqCfj7GSI8h1XOBnBlbTPYa+qVnQIwst6QVfNUSwC+8EuiOT9TR76rME97MwDR6vQZ83v22/e
# DATA unPj7bLJx4mosx1OxtlBLAhJwsYZOS27I+P3E0Ytovfzey+1l4VRiYVq262N7a3175ZsBHgHEl7lvcWETrEMR8aYWEo3br+7dmvj
# DATA ptwqiJviYqJ50MgMhacaQrZYUjCcLdJUwQWewdNS+TyKUb/46qvlWT0yPWm9g7fVm+utza2Nd9d21p1ECnQ1yYSaBFZX/ARW2sF0
# DATA wQl84JWn/zr50+iJbJFoYScxkeUyQG/JVYGWoqc/CBdixiKoDCy8XWuBO610Wm1j9rpiyGcl+2vvmMLumpKqxxxWKtlBZATqNw5i
# DATA eXH1GoVu37tHybjsshhEOxh1Sgdl1Iet4CP5CVz60vKrHD1qf1WeZzo4upu4KSotniG2XxcFeEpHUCKguPLQMUJNJmN5+YBiJFH6
# DATA eIB27iSZzdLZpUvinKAcrigCKPS3Og9OrqlO5voFkifFZwsoz9otNVe3195d27i19qZzjFWAOwdN263e5jfb2RgVOLnd/m0vKt6v
# DATA TaeVIPJgw4fq5nDo+ExIRCk9HuSkkN8fdTsE5ZD20de27OSMoDZYIer3Fp6y0zYmO8FTjWnb/ZlW/YvlXEp316p/167+PeZAMH+2
# DATA atU9oF+wUc9TVuxdaNIFeaBg8s32TFJ02GzUKU+ARizVELGyRcnJSv2wXeH0ZMgCIb+/eWeL3NgZhEP7r9ueRVb7+k/MuUP9sM8x
# DATA B0gTXoD0Ub2iuuA+hSrUrWpIgzqG8KZGkpu93lAZwUoRPIEmM1gUtwLNATzD30o3p34rZFn1+0eTjPNo4Y/DUfuImA9dGK5c3Soh
# DATA qnNr9BIvf6ANiy9CctyBvdRUY9GR+LLbptX91s7O5rbUvLX+v93d2Fq/mTq3jtbZjsy2rqiqgdJvbt15cx3JGLBZrLdQCcdBmFib
# DATA jI8HI5FJG0n6JgjUQGYIStAX/95be3e9tba5wTcNiBcUMBAtpWdC4GvfQ/havYNZMSW92E2/VwXp5UF71Mk6+Be5eaVwnmqL8P+W
# DATA 0uvxkpujAVDrvUTPKkpLntYStzoxaNgej729TytKEvoa/n2Doe56iDZQ0XlCc9agImQFC2j0XY3+i+WuoVYVJHKlGhLVGinX80zr
# DATA 1w4zJBwz5kjgxoF8ykAx+YE46qck+sKmRF10u9fgbvAP1sKRYUs1XBu8r+xJsn84Rqp9gB1gvQKqXZHJay4iRM2k/37e3N3DF0iG
# DATA udslHg69JYuMqn5/0DmFycTPLzfptZiyrncPS/j09dVLlA8J/1M+cybteqRfqmLo2Tn3pTbEBLZvTlBhW0P+vETPQRg+19NM7mRN
# DATA 8iLjLOlSHN4eAB/MFZVr4wHrtYibA2bOTBf7dn7wgdLU0u+Xms10QJZlstRxoZpeUq+0fmF9Fp16a4gL+sy6VcCLc5VJIjk76MEZ
# DATA VJuP9iOO/XyhRJu7VG6+rjezMnY3edmIstfbw26djeF1bQwvX4eBl6T/6qly3cQRiGq6HBmAxgq6rpoVA3jYapGp3PoWqs+ba6NR
# DATA +7TWzelfQaTIy28ow7r8W5N/4Vvo/EvuR1hPOdZdu0n4DMvtLu69wRrxuXtcTy9TqG52d2vjhgpNUZWJdh0ITrlU1iorWBdfX2Xp
# DATA ktiH0YL30dj2jxDKUmunsNRX7KrIyQo+46dRzRRdDpUEyhA8Jubn4axgrAszDRCKv40XTMnHPN0XTJmvtmouXUcqQ/5LJDJAgf2s
# DATA JHExRg4QAUYuHaArHIpfUQ5WwhIVS1ChkCFt2BIGPZp2WW6ufXe9tfEO/jfkp0i0VqJ/bSdDwb49Or2pAo1KDDKDyYpVXk3aETTk
# DATA Kovgh4MeEGgnv4YK4eNXZYEGUCoxjDo0HRbGjFWglP4gjdwHTZt9Yh1p5P6lUo4aNcayl2QlnDRkL8K4B+lxyBYWqbxYFmHx3+ey
# DATA 5U+L9eeC/297797c1nXlifbf/BTHcjwHoADwoYcdOGiHomCZHYnkkFQcN4igQAIkEYMAggNKYmhOxc70dLqSSmq67h+3pqq7q++9
# DATA df9WHDt27Nj5CtQ3mr0e+73PwQFFu9MZIrEInMd+rr322uvxW1y2ziQbSr2FxKXz4TYRYq27j+nEIeKzzGkI0I168KSoKLMBRTYl
# DATA 8CQ8Dv+iqOTgBHme9gRtMkxQhWD1RBxoxMSOC6oj+rRSzNd4znVQLhOMa7k8EqcPPOp0GebVhGOkVqTHpKSNAV4XE4oEFutB4CUX
# DATA HAvpS65cxU2nciNH87b66jqPpy1ZoPqV1dX69nbrbbFiQbylHKF4Tie2A3pCjVyEmXrSmA/XKFjWFu214n3Bj7sd0LE/gRO9HBPS
# DATA Pr4ZJUftMXl/RJSuSHCgUyMHM3A/w1GdErbBCWJOZ2oNQ4pxBkQ7kIqd4YXwHVr8cdXoWRxY9+IB7PD5nMw8BGXpRgHLwaxzSUHG
# DATA zVEzTCxvfJf7TTBmEv8kWNBwcgTJGVLKsfOv8Vm+FOFLOsWTOTAVKAlyY8hD/isqqa8cKwuUBVvBAIkEYXMW41SJwTg7P5c7CHWo
# DATA 6iTRbVjhaHBgOJufl6w4FMbGeVMDkWylaH6epu88cFg2hk6jG5oFE2TLWYwOU6LpkqBj6Lv4DX/OS5FHNiWmGb1VuudGcc1sNd9v
# DATA UQLD6UtQ7JdSD/EIQtwfr28/3gT1gDpr+pogyNplgsUpIMSShYKIkXQhZU9Jw8LLV02y8AOqKDUXbA0kPVNPQauDmkK5/BE8WW/g
# DATA gC9saXmgQaaeSW1KRo3yZgPCvGTNerOi61YDXqk5/CfncK9urL/9cG11JzDM5uhiJNuZ2NsmoOjoC1qhnO1UfVW+Y4x7ezJpA/cC
# DATA WBKfMhBzP5bJL+1s2cY4yEJ4COyeyZt+O8+zAtWMhoEDbQFKxoOeeDcpNOZ1nTDIxaK3mlUXMByMn7YcRhDyiPhD08q5hwy/gHdK
# DATA 0geQIwOrczb3UsRJ6dOYMg3eIuYC0qmivaqyd/c2Ww7wvUZMkQ6QWM+xKFA2CfI+RKUZv0A8oZkiK1KboM6SfAHXdtMrjvP3fmv+
# DATA /xz1eeVhQNn23+Xl26/fduy/y7ev/f+/Nfvv9ulgX5y9B2AshOAU8rSxPY+H495hD1Mrt80cR+SCpxMxoHyFAh9mlno2May7fIVz
# DATA 5Epj7MH+YNKXPwBWU7whf6po4Cu1IcOB/zLW4h/U3wMFpR/7Preyvb32YP1RfX0HIx9QEIFEReP4x4W3quTu0Yh2J82bxbe81/HG
# DATA fK0y/50Y+FjlEVj09vvtJInu43KkrUbvOipFhRgXYoiD4fgYnJGYY6Xa+njzNY/hxBrZykdvR38b3VlaJr9KdsqChNG7ye7ua2+9
# DATA uvtscbG8+2zpYPfZ6wfNmFmYZ8Uzmx5TR1usWuft0TEjMI827BF0xTdGGHHRqUr5nLYEBs8hcwFCvES3b98Kmidm7yC8ST1UhVRI
# DATA D1WIe51BO1b7SbHSh8TBbJq2TudWQDx/LUBxVlSwJg4Djwjow9+287YeVAJAE1gXWH3voDU3rsRywLB/4hL8FR3rUF47cImEHJWY
# DATA m1t/Q4Ofk5cOVNT9fsHJTC5WzOIz6Q178wP4JtZNDNBf40mRjxJj1QLDEdMrHdFb/BoabPcTNfFXtPrdXTqXd4pv5arvElTP2WWl
# DATA rapRLS81JRlTqkE5kGi5QuqX9+S89KWrCkzL7UWalkosD1fwm46AOmud1f8F7vhK+e9FZyut/1Zu3hSXFtxrxXkadkgoOHtPWYBD
# DATA KiGjiOFwI11qRhQ0YsltZgJerNzkZoEEu3y21LgzwAjgSp42i9PRyttwZN95Jw4sv6twA+I1CvA768PJ24D/4yxV8K7hkaiGHFgt
# DATA 8BrsyzfqX1SY3cFocfl2NE9/jLsDgByD2VjyU2rrp2b3HVpeDh7M8s0v5v5sT9quz5DRhZvRUtFcbPB40e7m5WiL5xPKE4vh+45E
# DATA BIujD/pD8kyxl4P0VamogGdgrO/HU7zV3t2SRLm6VV/ZmUaxJXnmSKOv9s0U+gq4paUSmyKll5tFT42NsiTE0Oy/z3WW+Br0rVX/
# DATA keiu8Xv9nqcSvQfv9gaHaxvOEk1p3+PN+ys79da9x9vvWZpO+cppr9vvMN/j2TbnVnolIVQHuCQlBSTGTMckRZqE5aJT8GFGJgLU
# DATA J10JphrQD6VkJ0wf9vWNndajlfWVB0p1pPSFGennTXatrvs8W9+yGLeuwXomDGE4C8WA/IXZ60PwpzQbiChlPGMDp82Z7NFUMEHB
# DATA jBEkpY6l6Hs1ZB14swi/lu6miSdOWSygw+YdEFxog0ZHpaXS0vIbylHJ9rzCakMVGpVxf9Oazrex8W9ckl5IB1+LzvS0ysyTVRIE
# DATA /BuGWIDwj+dzGm4QyzpX6h1qIuUIxcaa4i+yTbN4esbdBJQ4ksFYFMCksVBxU/BMKqYl5fGgFwLeyR7D1Y1Hmxvbjto2wFn80x3r
# DATA cSlyRqrni0F134zVa3EIprMBgwX6OtzG7CHSN+n3nGtKUMQZzFgStLxgj5DEXZsl7jj0XMig6CRcZRtvS9Kklb1E3iBbaaMZqsry
# DATA muVygthgbk0N9cMuFwaFUEDQ/Y6fCZcVoOcCvtsgAPqmo+7Fe1LdjccIvOJbeWhOZRVNuSLkBUsQwmdBErq1fDl+IAUgDQjK3JMH
# DATA k6lIWgpFG/C0T4tNqTVw5fYSB3DMFZaRa+L4o25aK2kwMBKNu+g54yh1i9YGxoWk1yKh5fjBhjjPgVcJnxJrgpstFRtLTcv5XGLH
# DATA Napw+ANPxRviuRvxDYOOfnoyRNGAHlw0MxZ15GXsSAGfLEmRlbTrvb56FZ4XAm1VNYFdpSFacZHVK7HJVuDe9yI8VhawJHmMhB9m
# DATA Cvv41biYm7HYh0Nz5KiZS1VRbzOgsJCPgTIKB1Xsg6hLe1UqnzCiEe/Vloo4+MZYm05aTFYyCU1hGhlqTxdsgSZHWjP+1tW059en
# DATA UWkILTENp5okVGpp7c8qPaq8Fey3jw4sMluzVTtvZbq8CtkjPWTobIZNZ0ohj5lO9SEDbAY/N/xKbNNsCKMUtK+ogIY6wxijchzo
# DATA mYZ4o6k9lczkUNb+Lt9ylahzM27rTIqyMtImol6DJefDLuoDWcdd4awgxbkwXXDSc4s8jNqoOAmOoHKPSAUjIE7sxaCrxbxzTp1I
# DATA HhUqgviB5KgSxpH4wl583EsS9PexFtNZjJ0VIhx3WhxUKHRRXOKWHXWfyQpk+lx6vtc5l+tQ2x04bIUwPWoYAsBIWnAS4rMGHpz0
# DATA aUGfUf1Ds3VWSVndHFagjmQ6/w4hm9VmYBQm/6RO+GvfGECqwdO5mMIcFmKYq5PuhC/iMUlOATpJEVLtlpyD85C2hd5t+E83oThq
# DATA UEPPYzO/xPjOyvqDeoix6xUlK6c2U3Y455pPfZa4ezzsAK5cR8v/l2anWazUSWnJ4uxcmmNMBnO8pFRrIkLz20FCmirpzsSkXVE4
# DATA ixeH+LE8O6aI1OlNT98p0/tSGQ1HBVG9GyrkSc1Bbz+/PNwopByS+rzKiOg6IFEh3nvsU4AHxs7J8ShRLm/dQQLORO1kv9cjxTdE
# DATA 6QFISW1Z5qTP4bbIFSAzh/Hfi2PPQSG0keIaeMU+SZD0ogQ9Q1Rm+x9UljKNqdTHDTQLO9nDoBwszZt7WvXO40BmYkhqyvDHb89l
# DATA UZLiI5fqELcb/qgwHHDJ5akRf7xGhWYN3LigCLUjv0InZr9SydvU2dl6zz3xy6fzbCwqk5xUKNKFZIH1g+IMGUotU4aOgZkcneNv
# DATA F4qwm1sNoXJszR1dezmVLpdLWUBARVxbHL4OsCOU+SQhjVCKY43O53bcHvQOQArhTG/aw7BhNS+YvE0m5sKLsDCf4dRzajhMJWrq
# DATA QYL7luPHqxPCOZKYUVDRFJlyVXLuCezY2pLa5rqDk2MEOy1IotFD13Qy0U3QBdpQfPjadV1BQW+6xXBFAZHVIJ+QCRBnFujI6Hd4
# DATA gc4iixiVpoxnSh1hyiqEaYIBvbl0T6Mwl126Hszpb/JUyeyDtt5SGjHaSbeOXyEO0JtDSR1jcENPhNzMZc46VYTKZHCuapqs4Ix8
# DATA 9kaPttyTAan652bf2ENjm3tytHHVYKrqGDBvnRf+OpDALf+/494h4/tdqQtgtv/fraVbr99x8V+Wlu9c+/99G59XX1k4ScYLe73B
# DATA AgRNjE4nR8PBLYgS2xhNyoJNcE5jCB1tDzRcpodLakFHAhan4xXI7nTt8SH6280pr8DRKXnjgSYDVq70xJO/KZD3Z3AafGk3QA8+
# DATA BjIVSCQZ8PKb7hdoehHOXTqBWxCKptOlIRU7mo7xJ07Xb+8JtucjIawyALJWpT3EJ62YL9NqSwUpq3GFApbkqVCmZ6mAV7aYyJZ4
# DATA lYAWJGAZ3M1djPGqPgtPeVWGSuhXPVuyqYPm+H6jizUI+rfASI7aY8QjWVZ4JHjFhCQRF2BP1Gn75JFWdtk+4abbAxR6g5n5xkp6
# DATA w91xbbvT8Si47mJ65dLglHOS6URKVieG02C7RckeemUTZgOQ+EWDKU3YdD1jVKTdZ99QptUMtRo3qaZSw3Fna/y3FIq5U8b5Gqvj
# DATA MJjqsViZNViF5gmmKHFyZDhNu98TYlKiF5obdJZwRCUGXl4aLIUuq1haGU7xUstZamExsRDqqqX/KCUZktEO+qwzX5C9YcQQ6rw0
# DATA dkIslPPE/fVtAFkxHvHxcLKwWErTe/YOO8Vy9k0NJTsDf6C3mur0L1XLlMiPnNYtp2jrVHMVLsipoCdnDujJ+bcLepLDkZCuFXTT
# DATA S7azMhNVSbtKg0nw9u1bTodr2u8ah+qNxWK69URlKkrhFjR/lCVxMqRM3QX81yApUJg9ESMAjNperSUO487GzSkF72Mt1HIOd6jZ
# DATA hGQvkVDAJxKlYp0yaCLFUq2NQxxxUYvOrPpE4zA6jdY1B7vJMFsOPhA1vr21sb7Tqq/f18n40Iz7BNspXiueuy0acJVem5SNDES6
# DATA lhEliPaHy7PBOSfoMOnyeF+CowLavJDMMCi/YLWTqnk1uo8sQ2KiJez71d4fD5MkwgwFKthbhbBNhgh4vo++lZj5kwv7CcDwwy35
# DATA CsfaEgaBuE5BMHtdEHzJl7ND+Ojt473e4cnwJOG4XI6iTdiTGd6SGkpzMCBAHm/g88a1GtMjBbyHD8cMyV8wYvELRjkzz1naB9uH
# DATA 1NQgJwZ3Y+U4Y7mpks1ENyowbyEriwo81gte0rIa3YyFdRBGJbBdr1UvmIe6PWHuE44J9dTfepWJ6VLIV6oSYF0AmvUkHbsryLrV
# DATA wrT6yJ6lEk498ThlYrDKGtmkCe+/BWkALL97sVpO+hOtBEy6BKwomqmN1Bq9jsxoXIuZQA9wQXMINmuYYdCSOr+PYNqqqOHTARr8
# DATA sMjKmB+qkkvNYpPyPB7tjyu94UJ/OAE/6gUdLuzBwVhOLsYgEClDXVNmdtwVAkiPz1F2oxaoUeUl5flTtfuCmjT1uhIR/EZaIc/+
# DATA 7fPp1AeF598/0W1M/3D1zHqKp9L9pHsMDmqhM6wTQV7wwAckHoE8N6oLKnCeAsmhDt84LO/AREINPLxAwK6bIahOOx3cFJ1VBsQv
# DATA 1apQmuXxwN4Y9BRGM9f6gv902lhxVfYoo/lF5QVOUCEQbCzEbshzidJIzcDdED/dNSkuFRrzxktNMoTVKHZ8vz2CLGKt4clkdCIv
# DATA Tgh3qrb0xqJimtxP6hYoQvUAGalFOcafxF/rTAFVG7Y2oGGZgymKR3iKZIxM+HqC8i8DoSSTIf1EOBQJhoIQL+dgd2HoFMPblBLP
# DATA oO8XtpqyM2K8kwHE020nBNxfsBMexZDf7WT/KDJODJAQ8sXPLz4GnKTo4usXH734ELNIQtLJj1/8AnJCRhcfy4ySsQM1Dy707w8E
# DATA q4gO+m3sMSM4fYiZfFnq4Jcl9BMCM32C1f7h4nOAb6JanESUfl2QKQTcb4YAezLoQcZiUaEBDxVdfCbe/zOmt/wnADH3y1htDxhi
# DATA FECMpIzDDe20u8doHov5AsJZmfhTn4bKZB7RZlcnQ9WD73+BqY9/jok3PwK0KzEy4Xyf4kZgoIvOzCpqRLssECNlKCT6J0MGUYAg
# DATA S7qljsO9gSQieQkIjeG4TPAtOQCfpzX1N5FJOhfPYzdHqDxQ+FlmCwfxxf+iDNBiOD65eC5rK5ypJXdeZHL5DBG+oGG/xEzRzwEY
# DATA v0St+iQ685bveRUuQv/PK5GZhpoB7QVV/0oUCC8DMhgkPH3xke2MqxeXYBaaS6GTCDCcAmH0oIrFdM3yYkF8SBnHWSsUFAKGXl+D
# DATA h+Xp59qD/SP7xMijDbNbgOF9jlljIbP276ejo6UQuqVCa7j+MiOrSTLu2eaOpAfDoDUcCzuApNg0R0E9KnVoMrQRbhSKlqnOU6/Z
# DATA 3f+/rbS3f1Qc6KUGgqlDQVqVItkdRrOidV9mFU5Q7+nsig4rMQrRREMKdK2HFdsdZOnG4UCgJzkcBHE5RlfWRlw+4DfhXrHZlFgh
# DATA bL2gOKUWWQMZGguVhXyJDLwt8kJUWbA512lofxaV9bvdUY2QueGrRrEyF4k2PISyLEAknf41lwpUrVvPC4lkLQ5TMgt/JC14Ol7J
# DATA D9GCFeYtVpSe+Fk1Y/pJdalqSXwujWcGT2HqlJrPXIpzaUE2trREBMMQaPE8kaQUPsrlwbCMqoERpitQ1wAiDPkQ5nOlywfgmoh7
# DATA FnuIwAyD2OUaKxwxbs7xzbNcs53QGzzrpK7ZfxYr9Xe8OGmTtFdrIKFJHoFlzsTERy6qybxYoVwHsJvaaPjTIOYtr1iw2FU6guLh
# DATA C3u1FV2VeQBAjb82rUcbnGm+KY9U1l109Yv3Tnp9EH60u59+e0Y4MFuD5wKCTYdo0xWTllrW6RTct5T2UHJvWFHHOqnCLkO2MVF+
# DATA 4BR4Pme5b+FEGjyq6HtuIbwl6Kal2RQzD0rLaeVkso9TfgBXCvFr7712/Fpn57V3Xnv02vbfk29b0OurUX2DFU0zuGYh4kMkPcLA
# DATA IYuiUHGt0TiySwWNHgkYRhBrcExKkQWtX5WLEKKSzWDOaqRI7XzO9wjBxpVUC4pzWY5k1G4ifelMlu9Naa6w36VfzO+k1sYaKXXV
# DATA GC27DiN5nrn4nraT1pjgOUWBWgUmcT2NXAnqYN7CUAWHydIprlxu0wGtXP7pSQ/T56rxlszSDWoyy9WMTzcgwNgtxEx9cjRLMpiz
# DATA qVGx+2shjKbClnJABlsnBk8IREz7lBtJJHT7lRt7p2SkPDBwYaWQ661SNveb+JasNWhVHedlszEm5KyPlWk2x0HLTPGLTCEY241K
# DATA F5tmPQngw4ZMII7DqizVVcQEGXgjWGLTjCXoiOEe9dv7gokBYFL8ne843n65+p7SNDP/lQmOHBhz0qUqbGSeV0NBU01X9WhBg+w0
# DATA NPPVqW6txlg5fEUVEsAw8ZbaFEneU2WlyOkBJZ4Ww3WS0OZUuU3yFzk03jhAD3qTFjdacnBjammIfMm9GJpZEz7QGTc0bIinngTF
# DATA 1JItlGMzit4hTxX0arQ9GY5GiJJ2KJFoE7pUiVYiybwwkVYvEW3m7LJoWRJn8QhBa6U7lRjBZ2gCvn+v4s0tNVpp3FDu7XQlJxc/
# DATA pAwVgCGeF5RR7lAAsclUUc/aoNfR4wYOcP4mYC5343Xf77SFuhoI+incXSyGA7YDu5Lq2iX3JauKK92K3C2PRuzMD7866rb7GL2d
# DATA vUu9g4+ZV+CRkyTszpxvxyNDIjcA1LXEt2K6curaE9LKTzPfoMM2mXwALy592/A2DC1gYxnIVac79fLh6V+UZhWOQaxbRXB9UHJ8
# DATA Bco90n59zWesz1C1lyuf5BSVSRy2Ve6Jpft+aJrk3NfE2hzIUceAvMz5kzNPKvaOOLeRslzwoU7apDmD9O9Tj5M6N8GLX4KuMTI1
# DATA oxdfvPhFdPF7OHPiJc5FEBwBVIAUlvOgrQdUVx+h1vjLi69BWwmK4z+ByvhrVJd/wh347Uwzk6KZyMG+w3twq98+hQwepJy5ep0K
# DATA c475eXm20Fv02xy4EurSuS3U+KKDqfXC75ZfTkqcgCyCoWjVtkubbP4tVaPy2kE7znHjP3DHIm9/UhTC0bKgILfGCWYOks7KlZXx
# DATA 4Qmws028U5BGTtH3Wqslto1Wq2i8CSbGVptfKcRKy08w/6AOqQGZJPtDTgSQCHFFWsxQXynlCNJ6dvsd0nJS2BaJT2yWhV9k9SMb
# DATA G2u+COsGzXHSzo4sNlYBTmU4osBPmRMGLc8oNqF9DhOwnIz7psYv2L0yKg6wlRmDUC5j2AxE/52OujWVMAwNijX5Dv6BtxJ9qoRf
# DATA FcM4KTipGrs0mZnewWEpme4RFgfAh8jpS+zmjnSHNw3rt+03gRQtj1HhNvKcGnI4Tb3Lh/BVmi5LlsLrOGYqQJKNBYvgf2vc/h66
# DATA 5nLxrveIt3G6BjraKL9CA5Vg+zPx2aCymjqkuY16MFVTDZIRtb6hu9XMmlpOvmjyNGu3kWp/82Eqmg50+J1PcvjdMgDgFXWWwF/K
# DATA FKCU/Jp6WmKVgHlfTFoL7R6tFlJAqwVMpdWKA66nxG5SvSRVZo4fdE+n5+UAM0LXQX8dg5tRfPFvuJV/Srt3ToOQZYUEu/KbUcBk
# DATA yirnEhlGOUcRptWGHf3rF7+FSqAwMqjCJv9HKB3qr0SCEp9zayAxElb9Mb77IVryUIYTMgGKdKVIvPYhJVoCXfk/GjnDsWWfA+2i
# DATA LQvrBARaOG3WIDyDnAYMUjyllEiFpb+OAK6rjP/Cg+qVw79nx38tLd5ZuuPm/15eXn79Ov7rPzb+a0vDvGOiju6YEDhIu+/FfyVv
# DATA is1JMMu93gRScUknB5b2knwxYD5qvMye2GL/hDBS/OUjwjD74l98fNhMZmRsYziuU2Pxa92WSuxWMpz3TKmpZHnBs7zcA8CK3uSU
# DATA DLhVC/LZjnEvxLuLceUnQ3Cgh+hpOMi8L33ayaPdVCvGhkORtLsWixrZyIqTb1SXbzcVrvT+cAwIqhoGCIPQtUcrpXUz4BAUvqpn
# DATA bUpiKX7SS5kApGZGGMY12Ko/WNve2XovtvGdTGQnKvewP9wrxPMS29XyTJYeIYGKZ6nc8BiwBDU7eFzWB8kmUasTmOA8aXMfQP2r
# DATA G1v3/YTMUFImFK2aM98Rk9zlA1NnQOPOqX7AJe1KI53s1fXAgAZFWSMixMfcNWlmk5RhsqLpoLteT4MZxckV+Gn7SbcctIcSXAc8
# DATA CED7vMSCDXws2BPkCWqinRuWf3tAeF1wlDnP00ctsL9UR7OPApwbYtD7KUJIGVivSMEQCACFGZI+PmrmLbIJl+wUFoolvRKGsTRp
# DATA emdjA+Ar30Oi3rbdoqgMGbfLx1Ebgwy30HanjD7m2sV6eBCRDynp/Y/RNsDcW4ahiANf91l7X1KsTFpHbNgBBM9aCIroW45zGbIj
# DATA 83qIt3GY4blRd/oqscFCjacD1KGrnwphndYc6zAleQMr7WEtGcVbK8qr1nQpKBkLLi6ee/wLXw5GZxhK/14nMawXllEhxYIh4x+K
# DATA doDCQFByQqk37spw5kAe+3b5AIKGz5aWS3dvn8dhx0QoKS8LX91Y31lZW69vAWZnfX1nw95IFCHPYkSZhwaQC78YHtLT6QO+GI/h
# DATA U8J20xOwkMLxMBi0N1zIfDCkH1exIlOqmCWk5NyPikV5A5mVxbWMeIsUK4feHWcIlgmExYCXPg2ooUKRcQQGoWp9lDEVuWJ8gvBA
# DATA RpEVyG0niMGPS2qo4ppmDKdjOAgoRKQepJgD6Nkcd26Rvx+Ra5kKGI9DaHLBPrITY4rH81wIzgY9TNgLAP6wmJ+cB4EF9aINqPzD
# DATA lh8zZYoTmxzAsfZzqGSj8XBqPLHZqCw0wV5KNNIGGRzmsR7uakq0YtDJmkYqpR9eKtFUA6a3tSlIB8yzA0AmSVbXU8VrlHEd4DKn
# DATA 7mFSkblQ44GpBPYhCDEvC0ve7UmhmIWVmDdlSiGUM8WMNaWRId97uOw9v7S4uFgsZsMnZg/QxrtiCwnnSg55/+bITVzMCfJOzK5h
# DATA y4FNy9WQw3SFQIAOYeeulEFFzE1NlpxLPRuSYebmHtYfrKySbElpzre/4f0v7xYoMRTY3oGBuiimWkAK3JWU7HI6s2uO3cofCQkQ
# DATA fDIa4WF5SiPSWkpLIbWFNmDt1JbOGm5aVFgUh11DWdMad4XYB2cF6RpRle6I0mki2wOv6Ev3Gi9A+YdNgShID/x3fMeUjRejvcCc
# DATA jHtmVl3atcOAQ8jIVJcjwlkpsFqmMY8wo6VEweHNGl7GDMMwPHXS0qLlQOBxUZlyCtIaTEcHOalUxXaoU9FPlBN4QG1peVRR7nb1
# DATA sgeUb/hwcpmDyVUfStxQ+APtr2MJ88ZCIZ8106dnrWNgWKUBPwWGSBSVA2PAJmf96xWnFWF4Hi0L+A4605qn1gDV3OuYeFz6bjFf
# DATA pHqQx+fzPbtERLrJQR3FJG4W9vpMkfFhjJ1Fmacp004c3mljhpNG/lOG5efd8PPRzHj68E8eMKbGT4efUV4BOk2EAbcvc5QwvMOV
# DATA lnFcmHq4cM6dOY4WL3msuNSRIu9xIudR4uqOEZmHgys4Y8x+vkjx+9PkMZfzJJL/FBJACTGRJPSRA/NfuLpp7cglbgpWmia4g+9b
# DATA t5OsKnEMVZlT5Mrzq4WwKKnhlU3WqBYkn3VdkUzF2vohtSS46uab0prWTOWS+xycEZZPpD8U5h/NEi+Qmh6tPdha2VnbWG9tbzze
# DATA Wq3HVqCt9E7i8KMRQdxopi7mVj9Pl9z5Mrn9CNJsECyUZbTE3Q0K13p0ftI2C/JFj9JfqeXg2ikDgMtJpX97tLb9aGVn9R3fggi6
# DATA da5f8GUkbtpgpMsVzQ4hwuafffdCyZh6qKPmQbJADfKciK52bH2RdaMOtKVNMxbWkZ/RjV4yU6OnCELLKAXhLOURWulUe9+mpymz
# DATA TsrLROcwcPtS9WQcxwKVXebU1QCJ28iIXN+q34/TcUvzHJpcJJw8o7Zd3/rhmlqFr6JAkURi/0ezV5mQoaTli3bzBOLgxBBEe+Ph
# DATA 0wSV16OTSVKZ8ySbRiByaT60cJpeOsmQhnV6ZupLmPBdgSBlr5JaGHFB5sxjgOaWkMmBCGhJ+EiraSAexkFT9yQnsq3OuNfg9YQt
# DATA ZcFK/ibIFnMBcK6AOV9SScMVMQa55uSMdV3rATSPfjTN7YHbimmdsyhy5dG9tQePNx5v05TsrGw9qO/Es+UINPquEwUuykB4j3c5
# DATA ubZQcKAiYgzRqwZC9JQngLYi8SU8+50rH5kTEISFKMD1DU6O95Q6Ay3WyEciBkZjDDao/U0FKyIRwUfdMeAoJIgphIhjuCgxig00
# DATA RspsDR5HmG1bieTYAq47t1biP4kywrIEXoU2wlhWnl3RqIyZfK6AMBghE5StImRVCag92R8ZT8Gs7UG+zMGhhu3dFNMnzt+4tmBy
# DATA oUX8EDSKvyYMHWwZ5kRlJf0AeH/pRmeAU0KNJgQoZxdpSsDP3sFBF9Uza5u69GMIuASwzqiN7axE67hDCHEO6Lg9MNwVIUdoF+AK
# DATA g0zCkSGd9a21L97ynoqKZ2gg0iuYpj6QAql1umAuwnukI3QYN9HDs6ae9EUH/ZjZQuPVVB7GBZwpn0fWCSiHR2fx6VK9UCdMeucH
# DATA nqUd86cCUikdwHStx/nVCNCvRjuCT6oJgQVGTj6Sr8rpg/3qSRdZ7zg56o0AsXZAcEfyoNVh/EnPshTaLcxRDe4Z+oHQzpET68s3
# DATA HgQyvEMcRRvieVuTIVKLQQo5zQR6UVwCaXQuBcdT2X7Y2FNxrT8q+Xs4JX1aQvsa+WkZV4Zjx1ap2vLKjPYltyhHztaI4Okgoyme
# DATA hcViFq8LCqLMMCV1FyG78CW864jyApD704Dx+aINs+NnNjOzShAF02UzOpQuFegPZUelVpm5ku2YpDz+xADZg3wa8kaRt6/pm/gS
# DATA 4p7uhRTzpCOc4bpr7lFSEvHnMivM3j3HuegvDDRJtWQs25xWkJcytXGll4jyJ5AZtoDTUcp06nQtQ9LD3N9c/UOPd0j30pRKaRau
# DATA e0vIDzMnv1rD9dU4dKW0gV4JVazFMOkcUUKTbMCXd9qWL71EDWczz7ihoRgsYrVRYricIPaMIeF6L6FqzXDyTEdWwNS6+kG+DB4i
# DATA MvOx3Xvec4Itmr7zTPUnyeVFontZUg2KTwbtJ+1ev71HICtxmj76So6T6WpqahcmT6QGxhycLS7tDYd90z9dHUkyyqPo5Sr1s1EV
# DATA B7ym47+Opepm6ltZxWr/n1SyPw+ApKpTdLtzypAwCmR5WWKaAFgD59zFLeJ4KPjdcNDbx6zc/DxBdh0BoKX30PdUESEQrfBymXmp
# DATA 2H7+9unQ8ezf6qKBV9/3F0xRSxtj/TQQko1c4b2fsTKhNAetJAiNn9Ilqxy/Hfa6z2iGjdyRxY41FqiEwshUr67cf0/5CPGuaimw
# DATA VTi51lnrCHMt3CHOgQmv3TUuSW7WH4rjdH599cZmnawhtto6n55doz1YLZatTWkRBSxnSSaA+mALJ45E0rQrxCB8qk8iQ2ClWIDY
# DATA 7FG8WVpcVIgT+8P+cBwo1rQTGySX1VbVCgarUOgWgTbKCZM6n6Ivavmj+UqNZ9wUtCRXklSlgi7MXdpQ9U3EiYU0faDBk7OrwE3R
# DATA aDuBUBRAV+xNxHOsDgQoKjAhdkeg8cHMpVLZN00++IvFgLWhXzWGaQjV1TSqBI5c8uGpdhY2c4C2YHtt/YGEb0XNvdL3maTI6q4N
# DATA jGMEy1Wn3QcjEYufYBpEREmcJw5rSSqR1OpOjtoTQ68AU88lYswoUAGpJA5BFYZ6hsnTYVkShM7oKG0tbZkMB0miwriWnc4pQjWn
# DATA 6grgrLQqHyNRRbSqRRBnNQDBFPdiKa/SDFhdolA2dSi3gwsNEYC2m67KcJ8gPz/zLNtco+0qg+5NspWBcELrnlYF0LJxxCbzSC3W
# DATA Ey20mnsIFUfD6Gx3QKsZs/PymHjnyeqtxaXF3cG5mXX8eCgOpZRciTrb4G41qSlPBPkfW2OHCxIU95ygyPSVLWG2PnblpQIAuYV3
# DATA RNCxxqkJiPh5BqHBNwgUkAfMLhXJnctd6E72F/C5BU0gpKIDcqAuFs0UMYpq9HdwXaFu2VOo4Y8xmFjwrppMAwyVy3nR7FaVKKf8
# DATA SohMUwKvdCmc8wMa+QbsGG2dUk4yBlkf+S0TmXWhhKRF6c7Pi06WLH7TOsxgbqT2sfSGMhlXIHt3Cgd7Z2W7db++WV+/X1/fkfxM
# DATA anNyQEanZain3PRG1GA5jHYczlI/A1axOqvOAEPswg03dZQqTpeeqqqh/a3zNgo5wk7afUbHou0csCEF9x6KM6c4wL3JHktyl4zE
# DATA CJn+6q/aGTwiliCiY8hURsqVBI4BgpG3B5ExiLgPa6Wx4hPQ6iaeAA+U01TDyENkzgOMOhTTTC1GCjRQSjwYxrMjLGtYn+zX8j8/
# DATA HY459U0bkNmGXKN9NzUkN58a8BKxveTw3+63qAFuRK7RrCJZcNRv5aHo5FFSJapA+5QQXx3em1WcPq+eAVVUzdhcXmc6KBeeOC+G
# DATA 1s85+4MBamjHgrX+j4e4TSWR3JC3mh1jLkEH6qRgoBeFQb0cXNyU1ZFByhI3F5OGxiqDd7fFjloucp+aBxWrQZ5fnfak6xFhsDkh
# DATA fzKT72rAQy7VM8Z5kx7UYvvDz+fjeW8rnLEcSl+FxwcMGfcL5J07B8Wb6dYC1F/MZXjcqj/aEGd31Cqsbqy/vbb1qO6Ab9iLu+q4
# DATA jtN6t/do+w1HCXoQloNC3uGYrdJDymhaS1nJr9K2yWkuMyEo3Bapl1H8loZweZVzZx52U9pIxvWcVRmN06yhmA4AajwvWU4xM7GK
# DATA M3yeP3PK0gjGyqqssZbQAqCRznkqFnLxuK0uFFPjarnEACn5bYfstSBLIGGbFG7cBoOQL+Q2g6MOeo8sYvY3cr1VsddpGlaqsUeW
# DATA DK5kAlcQWIpC0EQtt9wHpL6Y1fsBXFUI2iEGGubm0/BWg2vZZCGzDMWU9e3KFzPUYo2jU44LEJwimgSqMJ46GdBB24vdoMOMjV7A
# DATA gUSewSsYSZXZS+4p55tAq4Njo073uQpHYkxVbM0OjZsZkmHC5mZD5sJIujC5ZiiBpnplEQFdYien06nc+g1OWfXSfinGWJVv29BI
# DATA aWAcWiLOKY3bXlOuXK5I9CURwEyff19UL9r1sKLJxJOXXu+yGCMOIISwoyCvrGdMpYWW103XUMoWZUYdp81liTm1VihvtpOEHUcl
# DATA QTBYIB549sVvGGnxG/U5iCe4L40DiZgGnU1bqZMz/JO9mFrPIyeXX0Zx1ol1XbNlti22uVrBHflWhYz/jkxXZtFsiP6O3VAQchwb
# DATA PNF0Ym0xfMcaB7hGEWEQf5X0ftaN/ja6e+fOrbuzeKPX139oyELaKRU8OXqgiO4XxvGPA2HgtYIRGlBu3tytZP8ufocymmTp6yCW
# DATA pPLIQ0xSDps1y2HTnCbHQdPevChjGtG1zAe2+nh7p7X9+N726tbaJoYIbdUfb9e5b6AOoaIF49gdKIvey4XDkN3TCYEx49k5LsmS
# DATA 2e3Hi1oqlpf89M7/ac00OVSLNI3hXHRBu0qWjZ0hJjSQpnmAyRxoa3WipcIw0bsB40UZw0UHEh1qx96+rs8fBb++XBR1vlNmSoBc
# DATA ytj4iBzcmIZsSLPBDWg6EJT2SrDCoHIiaUzpiTgjr9dXeSH/18drW+5pOa0NnvMBTE0nD1iHre+fOWshvRbMWZgp8GnJb/5MHLWq
# DATA qs148Aok0rJPjCnoIcEcLufnGTnVUicVkjnnWDie85gcLCFwdMeTFvPaFjPWxI9MJnZReolkg641J33gPfOAy2zO/Zf9LaHBBNQ0
# DATA cvEoDwHXmUyOx2MaiB9SaUj0AWx4P2l14D1eLPc33l0XC/9+vXXv4cbqD+r3xWiJnQ6EdSwV/OfBdIw/5lw6D+X21PfTsnumUIxP
# DATA Fzqtntzc3fcCj2am8KNtUD/MG0ExPUPcTJ6AKI2Zq5kGqFhyu6KaaaSY4w32MjkD00oPZY6kky13Cu2n+RJN5bHn/QXZ8LJXd45F
# DATA /E1YtS5vpZrZHpZl1fqGshK+CnsxZTxNumIWxZf+6Zt46DPCiWQ0TNKF+Gy6O+z3ob6IHAoqc//pbT4hi9bV2RKv3jp4Sevk1dgS
# DATA re3/ym1f/tY7P184i11TmETKnrY7Icv0hRp95ALnjGkWtfzZKi9ve7uEXSHTUvaN5/EKOkVOSzxpOkXOZr+a3S72Muaa3EYLP6te
# DATA hvrdD6nwDQiWvcy+l2WA48KVYQ3Lyf96mrFwpgFPMTEacPIvYTy7nBlJZgrkWpyMy5l5967CPnTZnHzXtqUM29K3nbAwldGZ+QqJ
# DATA rk7GtobREfR17F8Kiic9lYrfw+EX0jvE1VIW3OqKOv7QcDsP2Q78EwmCQSgdKbnE1sgpZfjstBZLYJN4OnJJTrgSxqUIYVLMXdWZ
# DATA MdfQc0ikZciwYWRyRB0DI7bHodIe7B8Nx9OdOO+vbdVXAcECfUjqjzZ33tNxlD0JDzCDLcOyyiipTkJKGJ0RIj8CxBUNUFas5yXa
# DATA jLYScNpVMTKKdJQPbr5QmK2NHxmFEkka4e0yVjkcOGy3paa92mVP3fLSOrrxaGXNU1Wi3To/gitp0nv9CZ2T+hA7XRMFVBhPWh48
# DATA eRbRqiFnVMb5okXNmCIGHvVPYeRnjs3pJ1fdisyZk+gLYub+TlBHq/6jte2d7dhbiqS6YVaTrnoh9mfpXXoHVvd9Kjc9fld0TM24
# DATA yzwxao/3j3pPunyy5bLQ7TYaDva7b8oE9IY67dXoZIDACV1dYw+yxrQHHIfRBWMKJY7ZG8Oy106+XF+aSkY1bEYXa6PoXDoajy1k
# DATA gyQ4V4DtmdARgWIui6zlIlXgPiEHbUEe4U8sZzD9fHbXSwTH1Rq+b4yEfnn/SLxYwPeKGRjgVio38QhvHVp/H1DU144mk1F1QQO9
# DATA V28tUqhb6GGYZrkMKmMNExzSIfkW6pLZbguQ5syO3zWiE6vgWSVoPimDX+aoS8GZQkxF9Uk1aljuIKqqoqN4j0eICySeP4iXll+v
# DATA LIr/LVXP4Oo5hsi4mnpiOvDGmQMWQeJWeTzsp7mXuCUNDw8psPks7ox7mI6YjJRlqQMajqT+8Cw+bj8rg+kdHlpaPCYd5LMy9ze+
# DATA FZ+7FVDM6f5Rd/99LGEixg66Gq8+uo/SpaA65Kn470EXkBRu8LzrwYBRWEBjq5CVF6jMG8WK4D6Dwrj2tzLcHFOijivD999arC4V
# DATA i5V9BGYoFJ0nxC1GThAFCokGmn4HmTwHNusLgrcBlxIXlpYpGHU8aY26494QPOni5cUkPj9P21xhxBtyssQxbiqwBxzt6KttoT6T
# DATA Qe6eExFNiz/PFB2vm8bbgds2viyDJRiCQaXOttQmZH+23jhTb4hWnKu3oEmQPQcmS/sbche4AN00V7ZIU9ZaC0nHVUkx+3JxZ0Wv
# DATA g4aBXUaeWUyALlaXK0tLle8KEWXUG3TjHExBGTxhdB5s3K/fe/wAHj4Ww9eDc9tkf1RbjHEUJT+I31isvoEM7/btW1Xxn/F14aQz
# DATA QiqWEXEhfqOHCX3CqqHItOp4qGTKMoTBVhfgX32NRqa6wHpgy3udxkw2gUZKlyTJwiwHr51P48kkTJWlMCUOC656/5txv3O4l+1f
# DATA XEUwlYJPKY4J240C8Ocl0L2iBVlBX85fAqYn1SPQ1KhlKkNT9f45NKid6RoFeTizdZtBRVRum9i5G9lEyKI2pByjPWPy8irv9OME
# DATA QYVkUt/KyvjwBFbrJt4pSOg7UBi0WmL2Wq2i8WZF0Herza8UYhXhDjRLqMu1Rqz06WUNA00gLejeHxOUz4QPPazJ0PaXk3FX8eXy
# DATA ybjPd/g0UAZgctzBQKxSe7fyp8SjiqAXho/Ak2SZg1aReZ0k3TLwHf2LSiLZyMU8kFthCLOhmTEy5TKQr3gaonBrm6gCkw4whnRp
# DATA OtnbDkQxSvSIHJiacNcaIns8dI9lX3vHdhpSKuoZlslWFeocGVBMsIdwB0EM1a7H4k6CJn18Fv/A04lGnIJfFRtMIUgpLsoEeq11
# DATA To5HSSEIMI7lkoYDvxp45vjb5JPdQSLIq9VO9ns9hphmWb6f1cJubCl+0eiOD5OSTcwAuoLp6+SYi8HTV+DlJM+lphGrFjktKNna
# DATA LvDFRM2V256imgv1qmPB00MvgeKnDTGfF/C7stDRS6lOk4FOTZkLXNYZ1CEBwFRrLzPhLs/IqM8Fb3ZHydC30XizcuQSrTLYVkaD
# DATA DLxgty1w8fIVaw5pApiEPdBzjgL/Mggzsx2Su7u9l7rr2Wo1Fg0qYd2mGL7MSpVlDCRoPGI8rwbon4V0eCTWlRPOgaEWz+6u3BSN
# DATA zMms8PcmFp02O3kXYna1egOuOqIvmC6yq56dEU1rirXjeyD6yhk6pVnF9HVC7pWU2h5i2iw/yuBmWzy/xNrR27MPnOTZJfxeqOGU
# DATA JorGYjO7QkMESDtbGuQu/eavYra0+OV2VaMapc2TLNm0lEuErWyS05hbQtQVDWuh2ajVwia1WrAOWy1uEcxx0jscnCCwYgG+tvuV
# DATA 7bUHO/WtR6VI/37n8aaZaJ6u058CFVCKOBXLfEucxE61rsX3fyHZe+7Szp8kLmyfJoJW61CLduUEDcvwSXc07h70nmX4f9pQvVaa
# DATA XgVqmCsxZqB54iicYEZ0F+05XaoRLbr45+jizy9+fvHpxR8uvhL//jF68eGLj8SF5+Ln5y/+x8WnEVx/8ZF47OLri08uvrj48sVv
# DATA XvyjeBTu/za6+ALuPMeXv7z4vBJd/L/imeeiuM9ffARvP7/4BMp/8aH1XAT/h4o/v/j44rl48qsXv4LK/7t45I8XX0Yrm2tlcfVr
# DATA URbU9PxNaNcvXvwTFCSufyy+/0b8ei5a4DT4OTZYlH/x2cWf8GUsoOKeskmHu7K6Wt/ebr29svaQB+TfRFlfi0Z9Kv5+AaXl6jdX
# DATA +md8+Y/ieao0Mot78WsckXd2dja3y3pcSpF4/GvsxS9EkV/x91+L6/Tah6LC34RH7zmMXmQOlDMcL34lO/Bn8fND8RRM0b+IgaPH
# DATA oLFfqOZbY/biV96Yoct6620xVq1HENtzDwxGaz9c2anj0P1/KZOHHRTt/gP8lNP+FYyAuAiU9xz6S1YW7Bw0Ai8ZnVy8u7gomv7/
# DATA yGLliOPv56Lhosdeg6VBUjccG+qQ6NcXv3vxKzG3RIOzkGWEzcNBw8H8E7fqd9jfT8XXpbvRD3r3Uhum4wMC7UpbOr8TXz6Ddv5C
# DATA PPd5Ce9i9V8CYX4ufz/nYUQCrEag306qC+xz2H3WPh710RvQaxxSKDfNYhb/F9UgWiVI9fdAPHbLsLJPxWj+Aiv+UDyMZYl541e/
# DATA 5On68sWvgdLdApBG/4w9+fXFZ6KYP+JItE8mQ7OV5+lMWbJBdKHSHFrIDxf/KkqGaXouuMTnHuMIrBSezM+QAmEl/jJjWYuv/zO6
# DATA +IOYk58jbX+JM/GFeOorQT6fX/we71DdvwF2Jsr6AqdXUpngar8SRYomwF1xTxDlRxXYNP7m+vOX95n0hQx0+s3WsSg+d2/fxr/i
# DATA 4/xdXr69dFde4+uvLy3f/Zto8dsYgBNQvYkq/w+d/xs3bqx2xxMKxe5G7KQEUjjnldXGb9Itdp9GW9ISJx29KEwCg7Z7x3ieldpg
# DATA +ZsKIl2evAbnJ/l9mMxhHBFYc/q9vYgvw+FCPjJWhWmRUl05VV8FCx3B+WKOCmTpWBZIZ+mSZdhq0cWkFOGJhpXc4igwSJJ+YR4O
# DATA BiUEOeWw3IN2rw/nNmbStVhIIp8CjxS87ufIDyUv3KyLgwBwXsFzP3/x35nbAqtmXsnyGAgLuHF8DQ+KnZFENkuG+xyZrajiIyhK
# DATA PPUFbu3PYxeZ3hC4RecLjZh7An6I0BdI5Aip0WrQJXFYa48m0JvhyQQuksVRoVrfMdxeEEec7AL7w05WFjlnhAJI2hXCuJLOjJoC
# DATA W6N2b1w4GiYThvPQt0qUPMicuqQWK39A8r6Sb7K9RbwNvmm9JxQhhIdVo8giq2tEwQZiPp7nrFftGHtwYttHvESxM48oahJ/x7uD
# DATA 3fHuYjxVRUsHFhR8gEh4i5bypRApIhTmQHgEcZrFRyF74Hnh8xf/AMQAAubH+IqgEj/P9MhAkoBe+RAAS4vLt6N5/DO1wf/u0x6L
# DATA BkzBqvEggsjGi76VpdiJktznpmgpZI5fgnAZPerdU6n+trrtDnpCRcnQZUcw9d2fnoB7DDiHgwvtScKYtRLFGGwfQEMVRQAtInQx
# DATA x/gNvDjFVVJN7J2Cwr+oJtq6SsEszAfiZ3cWv4vGuMEQ/BzgG/pmdAdoUnnj7m10sEFGoaqVvdoQpWxvP5TRJknUwYxViGnaSxCT
# DATA AHyFJoyb/6ZYJqAmEhM5+Fl3PJRZDSi4hJ+nFasSVu3FnWE3IXwDc9nE0hFyak9g7YhfevHZfckZbGyi8nicMkhGIDF+AmwRqMiR
# DATA zX8PawFoi050z7NdN6+ifMUHYBxwlQf2ioLFhfSYoS3EuieDdm17z1XO1cvP0wxzZZ+B4RwEEj6dM+Go+zHsUsaICm4grjzHI9Bz
# DATA 72ySg1N+K63ghFIkSyR9IgEQH8AgaMkP/Ju2yJ9JA9erEcyThGFIor3h5Cja2l7BBVtfvb+98qbYoDhFzjG4COLd42HnpN9DzByD
# DATA XY1O9vq9fUA09ohA3BJszKKHEL9hZhYoaSRfF7ckPY3akOqEzL9JUpVlSn6pHY6Nxr1ScyrJXJX/5uki9L4B24GYhq+F7PMRCjsf
# DATA Sd0YKuxCQs+LX0g/TDDXBgdKrxa0rHfIS8AZq0qnC4JMwUtlJMqq4GMwya3JsJWIBwedpIAVyuRgNUoOttSE1JOSMCqD4dOCpI3K
# DATA yWS/WIFfohXHo8IU3oXy3hcR6t3+SKPAR/yQ4Adn9X+C0/pXpN58/uIfUSXx4Yvf2lmQAnugCiIZnU4XuAzLV5rspbfVy4lxPJ1d
# DATA MGVJDBEnqGMhhjIShYdkPJwbwenif9HQocj0e2xU4sheyFGU7GUIWUrVIwb4Q0HDX6JW5I+x1/SAT3DIC9h4wfMDhjEDui7EkCNr
# DATA /0jsOJVR95jsR70nkLATfrKA0u/ofFSm+weWYlhPKA+lrHUBbluwJzPlKb74/1HZ9Slurp9agh4IgLY8a4qE7piK1/+Ehxs1qign
# DATA GvKs6KBESB9Z8hm12o8aDphNbHxAECDFAP1MrHkcJOIMTp/bk+Fxb5/rcgdOlWPZQtj8kb9a0TU37DRrlgzEQiwrSYmaG8lANs5i
# DATA ZZNeeiip1+2R0083Cs1+GH2S5PMyGZJMfEqogpAUiQ/oYp2AvnMEa7yG0XfkOo8wxAe9Z7W4Mukn5TgwmwiXPEwqBx3g/AWzkvjp
# DATA XoyGJcHSu+1jN2sWXGPDpdcx44mD/kly5IQBQn3J6WC/IJ8RfRgMC0Y09zBRPvk06RjkTusSIhX7RheQu6HEmDpXzKMVbF5SOO5O
# DATA joadEuMgOAh8ZopyesCKLpOZyI0TIVzxD4V3b71xO3Ab+Fn0X6LF4eLrr2fx2Pvr22abq4IXiK38D8rYYRz9gJuura8pxhGhjUDa
# DATA SpAt3BVnKgdzzFQlVQhphV0NNaSYxFAzXyXWATv94LAQNzqDpLk7iG9iNw3vDDlf3T5mpIYkGMptVbyjfPS64+PehELvC2dwp7Xf
# DATA H550DvptMOmPemT1jhEwgOaNvBDUQ5zwh9493B/Sa/yWmrqUV2UKCGonJZxwG9E95iRHgcaBGGgkojB7YxSr5CGjJpD81NNGsu0n
# DATA 6I4iRhRYHP8Y8w+Vv4MKqWDCiWn5JS7+GYhDGW6JisR28eIfSID/Eg29uP/8jg0gX/GBTtBgWanPnpMlEx6JHWQ4E+5P9pXheXKL
# DATA FP+CJP3pxWeiMrBYfagNcL/ADc9YDFb9zO4uE0JksV0qDUJ0Kz8Z9gaFg/js/XOwnz8BL31yRSlZwy+ze1QQVhFz7zKvAWdzQ2pD
# DATA CipFku3kEARDSjibisEKZjs/Yi1GAKiRGHQcG9CQlZu75ebN7+srFRM8snm2XILEoVjadPElTWVLi0bz9CPBGdC/OeYACWptfBP/
# DATA 3owxFgKpXnbETBOLs91PNDqovefqwr3H5deFJ+3xQr+3p1MBL4jLC5ZcmPaQISvKPEGKi1LVN+VM3cQAkPimeO1m7MeB2GFkRt4h
# DATA V9th9E2UnJA6Or/2xPERi27WkKXcBC5G1I3FFvM2tzw1cZLhxGSeNcwgGekWT2sETnNjmepHLAQsXafoC5CwzqPS3j/ulhtEvM2G
# DATA QjwFqCAucDqvcYhWcB10efgTnBM/Qmb3J4vZcZtILKDG+vHlWqONT2RqtGdYTIoHovX5Ezyifh6trD6qK3VvgkZvsZmNuvvigCgm
# DATA kXQmz7r725jU5qcnQ/BvjEBn0kFfx/0J6WaSo26/L++T/kQIgu0R7WLYER0jubsLNLQrPrEROXmDLt4wr70G1157jVto0Aclp+IG
# DATA 89+4uCBp4WYsgwjtBKlx4/GgNxGyxn0jEmKraxvSdh5um2fk3cHKgZBlahzxVR6CiNhlD7uIw6W5tt3Bu23YLYLPIm+yGsMhOaI9
# DATA OxBIIISk5Ggonnv8qJ28X1sU0t3uQI1+7YZgdDSmN+Mbu6Ak4o3q7u3blxggXDy5hkcOjDEoYl2JQWv3oU+NHShJvLUxWG0LObzT
# DATA Htfmy+J/0eKt0tKd6uJiFfiU1fUtQVhi3/xZt3O/22+fbnf3a7fuwlOboJRP4DBQm4g9FstfI8tmk0a327l3WsPGJ2pgnbEIhMZc
# DATA KiomV0CMxJKgSJYRqvRMOUMBHWD8BeCbkHpvcqRiNcdSkjV8VRtGKIeplRY/WW9o+bLSro6BLJTpzQoTSRgqUEWNwVfstJnrYuRH
# DATA gdxU1jj/ppRpOXiyJjMr+09anP9kjIPivgVKq1E4tMRxR1UDbrgxu9qudkVal9sVS9/VrqDGq21HckObTB9Yz115dGo5TUtV3fRq
# DATA TFf12eo0SMio2jiBtitSGBQl8ym0XTFF6HDBTngqCZpmT1jUNMu/dDeIvKtWYl4YN7Vpi6+0E4YchRlM0oC2JhfnCsEq+mfFFJLh
# DATA dWdLoq9GP+h2R2iplPhFkdyK8cQNOb0H+/0TQDuPwDNjbziJk6gPaAR8IEkqfpb0RjzpyyBSXpZVYzCt1UzBntwp0xhe0UJBkZe8
# DATA 9SysS/MZO10mbQQ8TBYIZVjZRIKukYR50k8C+dxZfgE/JQJsM3qCsot1F9ocwngKyixkXvj6xT/Q8fHF/yTHDDxgonEeDphiZ3ZS
# DATA AJEbuqiyYTWmWXzTvAUtaeZwI5/i3R12r4at2/O0thQjl/K+Buv7TwiwBBO4soqMRDLx8pMeHFcMfqBTDkoEkm7UHx5WHJf9+OJf
# DATA DccWMaJVcYAy/BoRkk/nHu1S23XPWbcbmy4x7LCILjZr62sl7VAh/s/mdojYhY7UjFRq6U6XS/8nuiieHDxtHZ60x51v0Asw2/9v
# DATA afnO3WXb/29p8dbS4rX/37fk/7fTBdt2e9zrA+BDAoYWyBvKOESP335XSLGYTZe3oxLp33sDSjoLlogxJZg+zXIBPNgfTPoz+Psl
# DATA RyeTnnqB4mVm8wDk34BdJBVc6LBDEV5T/ObI7S/sHSc2f8dR7vadbK+L7uBJ7Wx+fpjIJAFif3242lp5iC7zq4bCd6qf3RZ5NBr7
# DATA GPiIfUJWzRcfwmlbR0B8Lm1uGI4h/v0tXBSviGl9Mwrw0wMhdD0FnKqLj8FHBuMJfvHiN/FUHz4xZi1jO5T5QCQE4VEPzZTGIG+i
# DATA 7cZC17KRftl6DW9WnrYFg5aDfef2Yh5ATXpzAsrqAbSomJ5QIFDJ0qIHs280foeeqj8b2Wh1urD3e/2+CySpa8kyp9mGNDplagWT
# DATA tOOkaqd9+sjWT4MpFq2vH6EOHcjhSxUgJMhEW7hfwpIntpmgJQ+MamT+NsvHHuez9v11GfvG3b3hcNKS7LQghq3EKrL9iTgeiUUm
# DATA JJphX0gyNVa5eKrfMoy1LAEkoJNBb1JLVdB4LyI+rFZlacqjeq+E9r6w/DByUiDXn8u94rg9fh816/QSob4QWEbMmscdRMsTw11G
# DATA B6+fDPfEAhedBmy+0fCpeKk/TBIYvn7v/a5UVIqz2GTcHiQ92PbwYOlqHsUovrzakTkBTF0pTUWGE4WL0Nm9RTPEqEkdIrRHqQpN
# DATA hVgEeSo6PcrKOjmqox9FTab3oBEsUlqr3UGq3tAu0dQcAqgcj4oo5EbEOXPFXtje63cNLePmMJnUFk6S8cJeb7AwPo7KB5HXDKua
# DATA NBUdIkKVT+AAZKjpDG0lesQbCyqmFOqC7OGoL1Vi3lPU5JjWUgXznFvzRK2EtBEoNMlapT8Pb2UU5Ftl4pzCClAo73bkBlmKKGhZ
# DATA NI3DELpi+MQ5nH89PertH9VIZqrgj5KUyszEYeJ1QhbE7FMkDfFWiqWJm/IbgDDaezrhBB88FQ9hDYVY/LDNDOKCt4NzgfZWzw7N
# DATA NRpr5HMSKafp++PhjQq68iWwHVAikpME8orTkFsWiox6uZ0ZJQbKC/G2fw+JVOz49DVHI3/CPlKCp70ppWcjHO/PFAt88RWPobSF
# DATA qOHlC2UxRtYjgijdh8QleyZkYawhUU9N6RZHODpcWzpKf4zdItFSXQTHTTewmMZCOX74Hen0kvb4uAX8FzwomFSR6Ow9sBjaBBmy
# DATA WizGCDVtga0viF3KrH9F8BhZvkwlB7IF6NxAhSGF4Eq0EoEcJziYREkdA+oq+vGCqqIf9dgB32AZHRfydn/Y7zPAUrmMuzG2jXh7
# DATA uSzYD9FcDXEhNaMT93CHgbQiI0E9p7WV/f2TcXsfbRdLoC2jhaOzkUtO1SwGU2fIlWa8ABNhvDFt/XiyjaHRxMaKc9+xGK+nR90B
# DATA g81z8Fi71zc0l+HG2K03TaoZXCLnKk4jeb1s0S2cvZB/Lhbv5xD++rFN2xefvhmRfxL6NP9RWmBTRRjkB3xDXvwaigAzKThFowek
# DATA BUarVkahaI+XuSUxdhiuAUCoUzadbxyjLScSWfBdpqUYzhDigF1TLdqqA8z1/fpWLvAvLoa6lFT4Z2Op2lRYVPJadakJaldA2Y+b
# DATA pEc075ssU5bKLJOCxbiYxaZjNp8m+mqnt+cXv0MHd6Ai3zL+hdLyFz03vnhBTLsjoIMPQaU/3H/fO5eBIzxCmAz4BCl+bbRWt+or
# DATA O9EH9GPr/rtb8vv6xtsbDx9uvGtJKoTeL8TG8ckIoHAkPsnBGE4vjmMrYuU74Cdr6zsm9kk2FoqPhyLTAOg3WmsP1l2l7Q+6p3tD
# DATA IR6tyZYWitmQLDO1KozQYowKG76nH0thmowxAwWYOG2KiwX4p8RXAFilVf9RhmbakwU1INnLWxi8wcwAi4mVEIMCjvgPw1nfTOd/
# DATA XyMawot/wIgb4pVhbVRsmz3M5WQYPmazZ2SA3YRNDmatyuhg2i4wmPefUK32q1QdWqCDUqKI/9JsDJSoptw+BFfEb8gEkKn/X1q8
# DATA c/f2LVf///ridfz/t/J59RV18IYM5KPTydFwcGvuxo0bDzl1O2QCIiqRTmoVWCec6p3SuGOGA4SDg7wG4+HJ4RFKhEpqzm0YOGon
# DATA YBBQP4/b+2QpAOAX1GPAlkM3Qe8LyCxbEBOcTN4RrLF/FfACQoRU38HVakLVphsfgGdY1gas7GTcF3VVxtQ6WSc3tgS3YeOYUw0g
# DATA 3mPUoh0eEJs4eIcxz+coOzka1Nle30JXfyHJGTkS5lYfrsGJCee8DxNMKhcpYcRzqxvrO0IQq28B1tbO1sZDfNwWQ0CZOh7247nt
# DATA +tYP11br9hmMQeqQYpQace7x+tpOa2tjY0fLNiFnsbnNx1uQwgMSkaaUWX6yJGreWXlQ38YQKdRicHaXzvDpABU5GClFSSYZhpay
# DATA XsSc2vOUXwBnjt5ATCWD1vYO5J19Qc4D8UJx7tHKj1oPNx607r23g1UaYfNKbUsppMbDQzHWCWfHGcuZFgQFGIqIZl+Kuk90eIxY
# DATA FZsQPpkcRXtgYhPrSIzDiJ5JSpzdQ8qlUoxO8JjcfhoxGcpIcFhjdH4jiquBUrPVg4yPeIGVUXTkthNsWHlU0cMFlo9CzOYZX2C1
# DATA iZFOkLUz7MIh6pNZzGUjpP5BP5SmsDHKO+zKQGieaFEKjolO6sM5tGjWCUcejpjdjq+5eYx042f3ebBV3962xW6nw5QjRc4rqhRk
# DATA v5ycm4MhqMUwAhT+KQTO37IYa4S11YAlH0A+Xx9O3gZycKLJjALOYhwl9M+hzBr4F9Wp3c4KYHyLFsGJGikJkNQRJJ2hXBIDSl6s
# DATA kye9IeriZAUNLr2p0AvgJcEsxJLqYhoa4EGCUBOpDQHgQPJqEgQL5kPtCwUL76mQLxOFVEBzWgED8rMC1gQRtNZV2aii3/uG0Ytm
# DATA Qz4Irk/H7WeFxRJORdntix6ZZtErskKchdpS4xG1X6uJUulFXMY4h+CUBiEKu88WF8u7z5YOdp+9fiC+fPegySnT8NmiOIMuLzbn
# DATA 7E7wxEC7C4GrN6PGWdzW84glAYw+MRF6UPzGv+fNYqO8fLvq1sFZCFcoy7woaC6UuQ9zGvI7IZ9WKsXlbuTfVXUYjs8LbMd4fM7T
# DATA 1IZTvQbXy/QF6vA8Y6HaJwx1pjA9rKQ3VTG9jeGVjmQrrjtU7Kwnpb0Y9bscbaUHbHSEMOns/cmPxDzAsMtTgm7VEJv1+lzVs3JD
# DATA tgHwDc9k8bzJiq6J6hI3cyzqCOTyg02ai7QWpeu/B1itxNQF59Zv42ldXqZxa+C4VZvBNI16CNAdpcDLPTk5LqhCG1hgM7NswRwK
# DATA U3lE0U81is4ZqhG1aLEadPlw54ozgfXRpAiWF+Uz1+klo377NGpjRF0bcjNENxYjBhu4UXH9D7JJ1vAK9FLZClHVIGW9eXgEKjeS
# DATA NRgryNuEZH0zWpI3VsXQA9/pdwcFGtdQBg8k3e0JZtSwnuXEdUz+eMDGKty0Tt3xPvG3pcXFwDtEANS4eXxmwazFbVJibIvGktGX
# DATA Kf2GZJbVMAt1Cu3226MEUpzgbImXLKosGPUcCHJIjqgikoeeAhEGW4LbV9HrAUSEH0NDtiR1GfXKS+Z2728p54Kd7/cFKVjykOFk
# DATA KZXFgliI8UuEj/7wkJk+ezrwngs5UyFVUSAjp+QqmPLCzwmZN7pybYCO9wrBSxSnS8mRjG229GssA5rpZlT4/UEnrF59d2tj/eF7
# DATA UqdqKVvrP1p9mKls9RAKlCgGfNLPkll1Gat6HoJyofFwSrCiz9yp0pNXIbgiGXapLlsJRsnvV9+h4PEA4IB8xkqgm4aKIEZkvw8p
# DATA jA86rh+UwaW0avWgw3H9Pl22kLoLdADisxXEeUx0ECgfjkjaKcQNkBEor95kfIA7ePzae+XXjsuvdXZee6f62qPqa9t/H5NrX+Xw
# DATA mPZ4FCOa6JVA5xBImQW/qCrykohVRG18MjkovwHRqNDzpBazm4eUQbhN0vPI7xajMTGldY31aRNNLqpc2dysr993STHVwUoNN2hU
# DATA qaVV1wE+ZfxjhqAm25DEFVfKacijpTw76GYxb8niBA5hkoC4B0embAozmBjlnZPoVh4rk8sidYhxcFI5ITPAb3ekeIHALYvPMr/K
# DATA HhpTnKURkkoTo3fo7qYtPlfE2a1zOGhUHq+v/FAMw8q9h/U4lQXLtvhTM830tXXfXAWS7vXvdcS0z+doOJawIhj0ZM/yseABDIGE
# DATA foOAmUHPBfwGHSeUynZrbXur/qAgC5FYG6lRLDlGUZ8ATgb7bTpomOUz1Iel2LKNctT6pNt9Xwo03vtl+32ni6Ceqsly4LRRsJ8O
# DATA 0GiqASe7xxQMjC8qDAfZb7MkaI/4F4zJE3R6K+whz24s04FFPdGowmNjIbV1+BEQgOkhcP3mchg8LJ3VZ7SmO+jwSQYGGbLNFsZx
# DATA GT7AqAHRIGrOMyh99IP6e3grJs9zPc573cPeYJBS0L36g7X13EUBegG1CbZ8BPTQpYPyDW+Sp4WQC76n78prDr3yQMWNrfr9ldWd
# DATA +v3IaEMT92DxRIPLBWynIqsvxPFH8KhEY1pZa57vSkAo/xxrGbTo9NqgPCby+D2rAkAdn8zcy7XoTNZImTtLijNyXlb5M5Bqj8Uc
# DATA ykJo8FR5SR76QasMVWHuRHmzctgf7hXieanUaFTv3gZ9ET6kngrWnAgJxXv71rKGDqMqQfzkyjO0CQjiYqsS8B2P1RlmVnyHjjyG
# DATA GI/beoDfGeMNbiRk1sAiGsbrzWLxyg/KMBZ6DzKk8V43a0iCG1IoYfKltqeX2aLSdp3U/SpjG2J8jklvcNKdCwS6GCms0/l/TvZp
# DATA no4ILRVpswLMGc5Fgtv9eDeZL7xV7T4D49hucrP4VoEhYVpNAz2mOV8UD9bg4cp88Tt21mow1lQeFathnY/mrMR9PgA6eSpI/QPk
# DATA Kx+wlPeBDoz8ADCW3nq/e/oBbJmgJIOY5Q+Sdn/yQSdB6ADoTGOpiTWvpYyyXGL08HLT8HjDFN27N3bjuBh8VTQcFCJYQjH621p0
# DATA u5oaoOTwVHrHXVOeIOktGCoGUUSGoM0onFH7Ef0Jv8Et5u4BvkBsADcgp+nniBlZE1dLEumFTvTGWqT9Bv4on3qqq2RsQk0Zg8Lb
# DATA uFThF97qHRcL7ZPJkVjiP0NVoiCURrXWJOLaEwTQHX8gJrK3XwQa290GTJpxvLtklG1uqm4NMdchCmvcEDzrrd09izjF9e366lZ9
# DATA 54PNle3tdze27n+A6V4+4G2z9ZbYNz8QD9yvr++srTz8YGVzja6tPN55Z2Nr7e9XIC1S0S2UK1OdKTZ+vDveHTRvxvFsHZguVDR2
# DATA k93t5vxbotZposwH3ynGpVThIKsZu3vd078zOmlCQKX93ottGsgqvwCwPOL1Jv8VZdyslJvz1YUFGLpk4fvV5s0qfWve/L43ht/P
# DATA bv2zpb3dRmOx/FZzvhGVF8S/3y//N2kt8t6TkF77R+1xex8CrBGYR/0S6wmfBAWpeRHiIyYxyG2CSem3cTHdWo7Ix9G68UotWlp+
# DATA PUtkVQLdfT4uRpyzM6Go73YyIST3SrRz1FUKW0t1R5pK8BwhrHZ0q6gADB/Lg7aWWp78xFFYfqXMvRPSDcMbADkiGwuX5PdzPtz2
# DATA AbF30lKOKC32UyloC/wWGcGj45MJeB9HD/EVxKAvQTsHgh1NsMHgPUFOAuJne0LA89GkfWiY3kfDpMdHZR3tSSLPVv3R+soqpJza
# DATA qm9ubK/tbGy9R3mBJ5Pj9mBBod6UVXNd+1kqNpqg8wXnN9Cmak4+o/hW/WF9Zbuuoj2lWY+dVgpa8RTLRExip6scCqnkZA9cahew
# DATA xoUzXfH5gvQMWqC5eEu5dbTQdaN25nrpnxtO8IRTltTO4pV92IdALQIOHBCQAvioTwYdrv4mSrQlyNwuyi2vsoGwCgJ5eR+uxYEY
# DATA 3fixoMLyyiHnxdZTYJ4j4nN603D8ZO+dgnLyMFJmgBA27iaj4SDpeidQvk4y0fKdu+xJAkdMNdew/YnHwSqun7jUBOLI22gmULBJ
# DATA VMY2rHLrAurlZShGLAXsIxbDqB7tQ1RqaUouOLWKJ3jrZ18Rh8yf7HYET5f/AJ9sHzrRmmO7zs64fQC2ll6C5WFqTe+hkdjRZWpq
# DATA 68nLdJzzOkBfwAvdCvvia8yQ5JMk3lRTZsIUiMKjYg2K2HLxb/EtMTxmyVM68cP61raQGpTybYzn7smJYN2F4/YIEFW5PAl6Dpm8
# DATA NErS4LQALwGdLt1+/fYbt+7efp0sGXBV7ERY5GXawmNHTboZFRZLRbEOCrejMq4OKleHzVruNNVMi0342BX06UZN+DgFUJg1fhwg
# DATA jMsZsHPvWKsYcaUlqm6uYdjegUSETFUs/xur10LkDxNN/sVr1sUDjmXwsLInxUyUCkpp5OePH6/d51dRvMCvOVfWf31c395Jb1ci
# DATA Lo1MN5SWjJg/FruO/MVJbhUUcHWK9xs7QAScwOYM3G3x2zaRiT5n6Z7yK8Qfr2+vvF1vba7svBNbLcpn15QPe1ZN36tPj5miJD1Y
# DATA BjQrXUPtsYuGpZ9PB8QyiEQVVUI1lWvJNCpS3xuLTUfpR8GiaJYz04OrN4rE11c2N1t0lEKxOoTxBZ7OtYh6wvBZpj5JKWqsvhkh
# DATA FKCHsFWuP9a11uAIcQAIn2d3b59LTQNrGPwuSUUAwuRSHiADQJbZCD0Netdby5lE9Ghte3tt/YEcAN6VQUsBmK/H7f3KoPuUi1Pw
# DATA v6WIvW5L0v26khy1heSB0lindwiiXzHgO5ZO9yUhvpPStUrVnzso3rIgoKmCuXCLXh4DniFD6ktMBEF2MVbI4A0JOAjugRiqrWcO
# DATA nFcQdYwd2QUnYUzAQvxk2D857oIjcMNyEVTekQ18nVRR+A2SN1GJvYOgcqVgLAF8kpkz5XGCC1JGQtBEdP3yHLCBxeQtXSlQfDdu
# DATA 2Vi5kVfjopBKlpvFpqHpUctQzN7pCA5e8V5vYEI8EiAcM5uiBnys+lWye3UL4gTEfWBV53Mh7wXTywC2ioZsSDMUvWnRO1fVerTx
# DATA eH0HKn774drqTiAZGhfvGO5w9qTeS9YaonR7a5GIwEYFckhQ7256Sav8FGkJ1FNehBXEPn1VkkvBpx1dBMWs9DoIR8BOllU0586a
# DATA 94mnjhOGy0KiGDWx/PPcB3wFwN1up8UbKW4MnZPjUVKQ9uhiKqoFB2wXpmC+gpJAHPGBsCFXcVQg/oJ6A+nWKdEtXCxcB5DCB7xN
# DATA eqCYMDFuVQAMB79E5Xtoeje6RtEVoX6hIwhFxOJL5ujALdRxeI0C8A6oejgos2fC7oCvISytDcebH+siRLo68mIh4oCNEgefu1Pr
# DATA pY7U2AI+VEaJ8CMMEST7dYWhEZfLg+FT8YVbM3NJYxqp1BLkoQABUoQECzr5ySkLjIbkYmiAAAAXMM/6wLFOVd5TwQtxU3tT0h3E
# DATA dLY70QSwY2hb7bbFlo3DrXRAqSKmSjyQvnFmpCGwRE0pm76UgCmxNamuAKPScRlaejTBXjMFM3mNR1zsA11TbswS17hht5aj79Vs
# DATA AagW3V787l2FWX6kbQqsGyUc490xQuygPgjc8+Nm8S9IbpIpG3wZSflookaqqmKyW62eWLGtlmhC/4Bsy2bEsrhYSSc79Yg+4ug3
# DATA zHOOqg5FLqzLd4Q3zhFmme6+ZxTWftLldnuqCWtYssrjd534BB2yTvrSjt9mNGjX3Fa7FnfOJ+94u/dkaBdDz4IQAF7aFOHEhv9I
# DATA 2c3pKcFaZWvC8BMW4a1v7LTW1sVB/CF4g+mqpZqISm7E/DsA0+E9oYcFHLqYYKSaEtwAzPPw9HgxhTsHzvShjFPygIkDS5Tj+QBk
# DATA xohdgaeTtA9Eclqk/tYN2RJDEmeAEvv6jREHA6Uo4mJ12Fu+DelH4PF8rlthdYc7qKmrrRBDVdg/nBo3zCU8+DwU3/QEOA3LngWm
# DATA Y8sNUS1SwxdR0zX6svhLXQN5OpGzlT4mjjCKLVp+15AQhxwLoAjHkcl18oAPgMXlmxsouiHEdQzpCs8Qz5Io044DwjBHMWYnXTyA
# DATA yYBHOuAZ8UdRWb9rBhIsguLx9eXFlDgVeIfj3rDGmoyfZF+MmqDQnfrW1uPNHYszqSZjz0QpBDsuJKiqagcghZuJBUzCE10xkxpw
# DATA d9W5A+1hh6CaiR2A8ekBkuGmqYApy7g44uAUmvNzY7vyw6uZie4ftQc+90SdMRIAInuQCQEUxu19wsQJchh5E3WmBuNMC+bKkus2
# DATA 74ODwL3H2+95/p+noUAq8h72u1kBxMsjIb71ftY1VyD1uxiajFAp9/FPmktnekcMV2fy6SQfZXPRt8jZkKaDOLOiJbXJzbqz6VBV
# DATA FVwszxcSZck4cgiZ/XDc7nRz7O3pHB4ZTpBTia6hEsIcf+qokCiGT1udXoK4ZRbUktcRCCGU7UR2ARUSaR23B6K4Dtm8kFin9mNz
# DATA 5UG99WjtwRa6mGB31rYsnpC6BuBnygqgW98o/bM3ee6dc/riMdSBoRjulPgcf++tZey9wZc1y8SNW/1M9+qaWeRwGISsf3rHLrFh
# DATA 2QU4u9b3MnatmeY//46hHNlc+Ys2CgioozB7PQ9Vk/UYk1vVwrbW1+lRMWMRjTFx9W72mgxEbDv5NVIpNkWVQliMmUiFrFMrI8wb
# DATA gAEaAIYmNMehJWWHtZDiPQViqFVbVKC6wehLj9rPQAkGNAAPuOo5fOkeKH9QKZdaH4PUwa6ixb4SS6eQKas75vrhQq8TS0YrLoHo
# DATA oPYTS7tkOXqEiK1wSawqi/CmCGbiuLi101IRRCwv1fxQp7mwu6faWXKK6oEHx3GZTz7l5tmtu+e7/GAoqmsGEk5Z4laHnUATGQwF
# DATA ALW2sACTbMkKlxQQrvxEOBNrvvQm5mzKxeqUA6a/jeU5O5LR3wMxAP0IM700EdS6DO6BjlpKxrQVclJp0S2wtT/ucvQTSiTTmSVF
# DATA 5yESig74M9YL5LZhN8R8C8KnbrtdwFLCLKChjkFNRnUSv4sBgSQ1whAXjVy7NXP49M6l4L6NKTREjWL42HfFoqsafS2/yjHQbWmG
# DATA 5JArkXhfSvK98nPES4lvoc1DiWEvw5PJMSoQ4arSxhNga2P14Zrum59+lXZcqapEXBvwCY2bGbOJ/hBcMM1lWrm4Jk3lgvreDO+E
# DATA jmw0T0lfwjLBKTgUwAB1eoOa8eb9+g/XHz98iHdALpDrj/JNqZ8hEeL1pcXFsAyesaxXNx5tPqzv4M5vL+189KChZaQ8oTOlzxhH
# DATA dTkJp3dgMsEwOXGAPMEETB8iGS4vvksR5FKCFa73jc06r/egwMGcyQD1aAbwgHKsMcvacuLpMzPV6mHsn8BBKwVkBHWDdxfdxDWY
# DATA D6BF2k3uJ6nr7fXjA697OncWp+xC7KFpY1LD2hRjby9hdHT7sAJNaOqVdKdoZExCcJ6g0g1q9AkO8Hk6QgyK6FSgAXr63bZoIcCZ
# DATA 7Y2HTxNITsxaC4CeAQqYdPunlTC3TFOHpB7402/msrKkC24WeQQsMWK4jKmvZrqRWKuIYevZOyWHFhm0+XLZ1AxCLWbXiV1GK6K9
# DATA O/l5nE7GY448hHe0WXDGENFiWrFBXfL8POe8jNtPROfRzaGqXmLXcnauUU3Sbjf8oH+QVbhm4iEXhM2QsWhQzk2z374890CyKTdU
# DATA jgzMDz1qIzszJnJstQq9waAbCsrF6xgnynAH5CotHa1dGy7jgCJgeckHIbcAc1yQHBjQmwG5JSi6uwjbup0OzraorYCYUjA2JFwY
# DATA 99fvFTO1YkGBXeYhg4qFqLW2kaJlsscvc3ezhtmiukCj/NMNz+Uz9BnAskrRfCsc4KqrmrnFXP9DPF9aG5rS0ktfB//sTXda6Mpf
# DATA Mk7iOpYCHU1KqUfzy2udU9Qu09hr2JA9TZdraSheSp95SUt7VgNTGzcNXfBSHVCOTTTr4M4jZ9tl2PmqAveJ9fq79S2nolejjUFX
# DATA YeqioPGToehouw/8ODk5OOjt99CxC+L6ZIwihGiB1gFGpS0OcEe9BEFtvFB0E6jL5HiMrqDwKCXMQjU/D2Nit2C6GuACZaBcFqtl
# DATA vMKlN1NDwF8e2Ssb4SvnmSGl3Aylu/J8pQNTSJEuXV+1tt31Z2XWE+7TpRTxqZLIt6N+T1N1eyr5sANMKVUNP1Vn/+2o5k2t/F+K
# DATA Cj6XjHuVCvkpzksQcG49NJMaPpOAr0r5bujdL6Nxd/XWaTv6S/ud5cImz9BZ9wYHw5BmnsNKs+DCdSQSIQDlLiM5mlHPDfdNE0JI
# DATA uz6F5IpXojjHVrD2fDoJX7HivBW20RtqTaKyw2pOdRxqmrSKnYes2yHmy2p1bI29K6EbGJB+zRjp8P5NUWpu1mgDRGBjY4fjcSwu
# DATA qp9gQezvNu5Z+6SJQ4BBzK219bc3Wm+LBc7lAWUXU+NJAgXU13e23jNLQMJ2HLicaaI9HSZJ53CYm+n8b69POweDQXy652auiIt/
# DATA 04l7KLfPxy9+hXm5PoSflgdDyrlIpgSsZcBM5FI8k3JbCADQvrIMS3d05arwJkYU1iCqME/Iz1SNNdIyq6vxe2iv/W6aqlqDDGhT
# DATA ItJPytPomd7RMAEN4gVqgYSRkJQ7NL0eLhzMc6RoPbjxQ5mYRk/Tmfp6XuXENmeywHMV4iFe4XvhBXy+O7ihQgDS2xHKKm1sTF6H
# DATA ou/po1Cw3uJMrj5yYcIBaau+cv+9eJamzHQsu8TxzHKwZypQk6NZ5Ss1PXuXdHQyQRoCtSOb8qJsQChQd6adjC5d/avRPdIqQ32U
# DATA Yhdx8Y/bp3DcwoxL7WjQBdz4EWWJ0XmWKnNTtbOKnnlAa2G6kioa+ZQkAyXsYnHpbPAb4s7/rJmxlWMNsspVIVcn5Jn79OLLF7+O
# DATA aCeVraZ0MPn4rj7B7LWFZFUyti7DiikBHsPc2DQOfltsOZWe3eUKSyg87TMRNGNztB6tbT9a2Vl9J36ZWebESjDJ/3rxOz9b6meY
# DATA KRXS6f2SUgjGUyZ16nEtj8lzmqjnmF2zhbxw0ak6H6o3kO3Ed/rJTkVUnFq8mz3Hyf9gpNFxHTanp9PJ9i8IWwbsRCMQEmfmKAq2
# DATA +jxFXL6EYSdTG/WNGsFfRZQ0PnoQhgwEEUaoYe9Ee6cUYzoa9gaTSrQpBgECiaNNVLQsDLoTOGQHSmVlA0SnDkt4vhF1RPvDEeQ1
# DATA U4rOTq99OBgmk94+qDAnQ9pf9mVa9EuZ7FPs8S0Twj6/GtRYDlNNX5fmRR75k28z10w4HHpTyhVen8LTvkplbDJp2dxV0rNHy6i4
# DATA pknBAPzt97Z36o9amyurP4CMKdKzSRwENx/vxFk9DeZNNdbAKu48m/YyGHSIABwj/et3smrC8Z+WsdXYpmTCVj71BhVWl1Lv8cC5
# DATA AW9OIvTL+YfkkqDgOCUV78e9RAzCoQ3+46mUUp9WOWAGvWfbiL9YMHNcVnaOKCXi4aPes7VByUqAWcGXkFfRqzI9AAIDtCb4amIq
# DATA Z0AbCNYeXnGui4vYDQYUDV6K2p0Or/fkZCRahZEg6sVi4B1Ab+HTaeGOZ5MMlK3go0TbCxhzz22hIeH8oYVwWtGimXeA2OGxKFMU
# DATA w6pOz7xqLUJCJBj1T2UsmVgCJcQQc97aG3ZObVwNfEidOAP2iO6g05K4ggV4Ku0hAlMsxKsEoVkGQAyZEVMCKgaUlIECLIjFEkIs
# DATA ItpCnLfqh93B4URK3GDMgn67/qb4un47CfX+KRqmScTAMqwhP8LJS6M/MzA+m6hMOAAtnhFuQx7k+ZApGmEFQDRtj7stRgvA1nBv
# DATA GR/BBCUmiATxzz0EJMaTD9ZQTLfs4r6HlHd78RYIWNK8Fb+9sXVv7f79+np8nkPFK08XMhsp+Gg+qO+Qty3eITUz5IslOSLOtofr
# DATA hi0DphmNG/vChUNkc9RP6QgSEHwK8QIouSm0fyHVzzarNUqLDUWTFdYps3m1LT3spjZUojOmtIfebEp4p4VsXHDCT4TT4fI3F0GW
# DATA PqZYPaKf07fFyw8jERxH887eGgolf8naLXdkioK9FO0HIo9ztmxzY/tlm9ZHjqwozGBCLUjg6HPuRjOTxLg8wpZWYZ4Wb9sZtwfJ
# DATA QXdcrsPmRrGCrH7jtwVlVHqJYI69iVbNLUbfg1NLQT+DKksbJPfKiJlxPg0ERJo93HcQ9tNpSzHTHcMQYaFkiQiH4zNhvNBXwAUC
# DATA 8U4wLp5xyba6T3qoXjj/tpdsiDCxpS9JnLj4Ftr7FE/510mVy3fu/hURJcxYAMNBh4Z9E7SpOTXH/0ODGrItTRKjrVgheUm3q5mf
# DATA 7JcvtTekEjmJhdfk/Z+BvG017rdE2CZNe7aZq6DjdJnaOhzctg4HYLp7e+Px+n33cPCNqkWtBn2XPHiUAgiWk+lbSvqe22KfylIj
# DATA 6T5dQpfkzqMxFp1hS8iDAA9nnTHN+8ATwg+QWkU65tA0+V7z8JRCBDReUVB9SMLG9TAWoPNyyNrp3sefhelhy4wpuL2x+oO6SeVm
# DATA eZbHKHrcmMqniVRAkYtOSaphCHMdH6oGi5VA13dNxwRWVOGf1sEQkwVhgtUe+MNzck2go1YLpJhWK5ZZj8cJOnKI9YffKyvjwxOA
# DATA MdzEOyrTFlhIW0IG2m+1isabkJ+s1eZXCtrFEZ03N1EDzkDD+Eucz4ajyYJy2ZSWm2Bh5k67fzQEZOMagRyjeKidJh1kA4RJl0Gn
# DATA YijKEgkTn5WhJc3Mbsg4yMyHSHlefDPtfr+91+1n3EczW3YV4A2aXgCqTTPuM3pvxhOMS8mN4GBWfhb/wNNS/wShqriZdk96bGNd
# DATA dNElt9HNt/4MzuJbJ5TvhtxKaG0r2GrIFQK0opMqiIoqdiisjgOaSzNv4Ftk3sCvYsD4G84Of8eZ4O846hIdPVwvUZCJMwnA+25V
# DATA HPyE33mk+RePanYlHnVakG42hKtbda4KeEXoYhFbU5dVrKDDqhy27MLMNZZRosafwIv4s9fRcxNCpSe9tFtUce5vrj/Xn+vP9ef6
# DATA c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9ef6c/25/lx/rj/Xn+vP9Sf0+d/w3bjLAKAPAA==
# END_REMNACUST_HELPERS_V1
REMNACUST_INSTALLER_PAYLOAD_V1
if [[ $EUID == 0 ]]; then
    bash "$directory/installer.sh" "$@"
else
    sudo bash "$directory/installer.sh" "$@"
fi
