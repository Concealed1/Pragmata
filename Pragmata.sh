#!/bin/bash

# config
APP_TITLE="Pragmata"
DEFAULT_EMAIL="something@gmail.com"
HOST=$(hostname)

# logs go in /var/log if we can write there, otherwise ~/.pragmata_logs
if [[ -w /var/log ]]; then
    LOG_DIR="/var/log"
else
    LOG_DIR="$HOME/.pragmata_logs"
    mkdir -p "$LOG_DIR"
fi
DISK_LOG="$LOG_DIR/disk_alert.log"
ARCHIVER_LOG="$LOG_DIR/file_archiver.log"
PWD_LOG="$LOG_DIR/password_expiry_notify.log"
ZOMBIE_LOG="$LOG_DIR/zombie_processes.log"
SESSION_LOG="$LOG_DIR/user_sessions.log"

now()    { date '+%Y-%m-%d %H:%M:%S'; }
log_to() { echo "$2" >> "$1"; }            # log_to <file> <msg>

# ui
UI=text
if [[ -n "${PRAGMATA_UI:-}" ]]; then
    UI="$PRAGMATA_UI"
elif [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]] && command -v zenity >/dev/null 2>&1; then
    UI=zenity
elif command -v whiptail >/dev/null 2>&1; then
    UI=whiptail
elif command -v dialog >/dev/null 2>&1; then
    UI=dialog
fi

# colours for text mode (off if not a terminal or NO_COLOR is set)
C_RESET="" C_BOLD="" C_RED="" C_GREEN="" C_YELLOW="" C_CYAN=""
if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RESET=$'\e[0m' C_BOLD=$'\e[1m' C_RED=$'\e[31m' C_GREEN=$'\e[32m' C_YELLOW=$'\e[33m' C_CYAN=$'\e[36m'
fi

# blue theme for whiptail/dialog
BACKTITLE="$APP_TITLE  @  $HOST"
if [[ $UI == whiptail ]]; then
    export NEWT_COLORS='root=white,blue;roottext=white,blue;helpline=white,blue;window=black,lightgray;border=white,lightgray;shadow=black,black;title=blue,lightgray;label=black,lightgray;textbox=black,lightgray;acttextbox=black,lightgray;button=black,cyan;actbutton=white,blue;compactbutton=black,lightgray;entry=black,cyan;listbox=black,lightgray;actlistbox=black,lightgray;sellistbox=white,blue;actsellistbox=white,blue'
elif [[ $UI == dialog ]]; then
    DIALOGRC=$(mktemp); export DIALOGRC
    trap 'rm -f "$DIALOGRC"' EXIT
    cat > "$DIALOGRC" <<'RC'
use_shadow = ON
use_colors = ON
screen_color = (WHITE,BLUE,ON)
dialog_color = (BLACK,WHITE,OFF)
title_color = (BLUE,WHITE,ON)
border_color = (WHITE,WHITE,ON)
button_active_color = (WHITE,BLUE,ON)
button_inactive_color = (BLACK,WHITE,OFF)
button_key_active_color = (WHITE,BLUE,ON)
button_label_active_color = (WHITE,BLUE,ON)
inputbox_color = (BLACK,CYAN,OFF)
inputbox_border_color = (BLACK,CYAN,OFF)
menubox_color = (BLACK,WHITE,OFF)
menubox_border_color = (WHITE,WHITE,ON)
item_color = (BLACK,WHITE,OFF)
item_selected_color = (WHITE,BLUE,ON)
tag_color = (BLUE,WHITE,ON)
tag_selected_color = (WHITE,BLUE,ON)
RC
fi

# runs whiptail or dialog with the options they share
tui() {
    local extra=(); [[ $UI == dialog ]] && extra=(--colors --no-collapse)
    "$UI" "${extra[@]}" --backtitle "$BACKTITLE" "$@"
}

# swaps the @@OK@@ / @@ALERT@@ / @@ERROR@@ markers for coloured badges
mk() {
    local t="$1"
    case "$UI" in
        zenity)
            t=${t//&/&amp;}; t=${t//</&lt;}; t=${t//>/&gt;}      # pango needs these escaped
            t=${t//@@OK@@/<span foreground=\"#2e9b4f\" weight=\"bold\">[ OK ]</span>}
            t=${t//@@ALERT@@/<span foreground=\"#d98200\" weight=\"bold\">[ ALERT ]</span>}
            t=${t//@@ERROR@@/<span foreground=\"#d93025\" weight=\"bold\">[ ERROR ]</span>} ;;
        dialog)
            t=${t//@@OK@@/\\Z2\\Zb[ OK ]\\Zn}
            t=${t//@@ALERT@@/\\Z3\\Zb[ ALERT ]\\Zn}
            t=${t//@@ERROR@@/\\Z1\\Zb[ ERROR ]\\Zn} ;;
        whiptail)                                                 # whiptail can't do inline colours
            t=${t//@@OK@@/[ OK ]}; t=${t//@@ALERT@@/[ ALERT ]}; t=${t//@@ERROR@@/[ ERROR ]} ;;
        *)
            t=${t//@@OK@@/$C_GREEN$C_BOLD[ OK ]$C_RESET}
            t=${t//@@ALERT@@/$C_YELLOW$C_BOLD[ ALERT ]$C_RESET}
            t=${t//@@ERROR@@/$C_RED$C_BOLD[ ERROR ]$C_RESET} ;;
    esac
    printf '%s' "$t"
}

# ui_menu <text> <tag> <label> ...  (sets CHOICE, returns 1 if cancelled)
ui_menu() {
    local text="$1"; shift
    CHOICE=""
    case "$UI" in
        zenity)
            local args=(); while (( $# )); do args+=("$1" "$2"); shift 2; done
            CHOICE=$(zenity --list --title="$APP_TITLE" --text="$(mk "$text")" \
                --column=ID --column="Choose a task" --hide-column=1 --print-column=1 \
                --width=640 --height=580 --ok-label=Run --cancel-label=Exit \
                "${args[@]}" 2>/dev/null) || return 1 ;;
        whiptail|dialog)
            CHOICE=$(tui --title "$APP_TITLE" --ok-button Run --cancel-button Exit \
                --menu "$(mk "$text")" 22 84 $(( $# / 2 )) "$@" 3>&1 1>&2 2>&3) || return 1 ;;
        *)
            echo; echo "${C_BOLD}${C_CYAN}=== $APP_TITLE ===${C_RESET}"
            mk "$text"; echo; echo
            while (( $# )); do printf "  ${C_BOLD}%s${C_RESET}) %s\n" "$1" "$2"; shift 2; done
            read -r -p "Choice: " CHOICE || return 1 ;;
    esac
    [[ -n "$CHOICE" ]]
}

# ui_input <prompt> <default>  (sets INPUT)
ui_input() {
    case "$UI" in
        zenity)         INPUT=$(zenity --entry --title="$APP_TITLE" --text="$(mk "$1")" --entry-text="$2" --width=460 2>/dev/null) || return 1 ;;
        whiptail|dialog) INPUT=$(tui --title "$APP_TITLE" --inputbox "$1" 10 66 "$2" 3>&1 1>&2 2>&3) || return 1 ;;
        *)              read -r -p "$1 [$2]: " INPUT || return 1; INPUT="${INPUT:-$2}" ;;
    esac
}

# ui_password <prompt>  (sets INPUT, typing hidden)
ui_password() {
    case "$UI" in
        zenity)         INPUT=$(zenity --entry --hide-text --title="$APP_TITLE" --text="$(mk "$1")" --width=460 2>/dev/null) || return 1 ;;
        whiptail|dialog) INPUT=$(tui --title "$APP_TITLE" --passwordbox "$1" 10 66 3>&1 1>&2 2>&3) || return 1 ;;
        *)              read -r -s -p "$1: " INPUT || return 1; echo ;;
    esac
}

# ui_dir <prompt> <start dir>  (sets DIR, real picker in zenity/dialog)
ui_dir() {
    case "$UI" in
        zenity) DIR=$(zenity --file-selection --directory --title="$1" --filename="${2%/}/" 2>/dev/null) || return 1 ;;
        dialog) DIR=$(tui --title "$1" --dselect "${2%/}/" 16 72 3>&1 1>&2 2>&3) || return 1 ;;
        *)      ui_input "$1" "$2" || return 1; DIR="$INPUT" ;;
    esac
    [[ -n "$DIR" ]]
}

# ui_yesno <question>  (returns 0 for yes)
ui_yesno() {
    case "$UI" in
        zenity)         zenity --question --title="$APP_TITLE" --text="$(mk "$1")" --width=440 --ok-label=Yes --cancel-label=No 2>/dev/null ;;
        whiptail|dialog) tui --title "$APP_TITLE" --yesno "$(mk "$1")" 14 70 ;;
        *)              local a; read -r -p "$1 [y/N]: " a; [[ "$a" =~ ^[Yy] ]] ;;
    esac
}

# ui_show <title> <text>
ui_show() {
    case "$UI" in
        zenity)
            # --info instead of --text-info so Enter closes it
            local max=22 total shown="$2"
            total=$(printf '%s\n' "$2" | wc -l)
            if (( total > max )); then
                shown="$(printf '%s\n' "$2" | head -n "$max")"$'\n'"... ($((total - max)) more lines - see the log file)"
            fi
            zenity --info --title="$1" --width=620 --ok-label=OK --text="$(mk "$shown")" 2>/dev/null ;;
        whiptail|dialog)
            tui --title "$1" --msgbox "$(mk "$2")" 24 90 ;;
        *)
            echo; echo "${C_BOLD}${C_CYAN}---- $1 ----${C_RESET}"; mk "$2"; echo
            read -r -p "Press Enter to continue..." _ ;;
    esac
}

# email
# menu 7 saves the smtp settings to ~/.pragmata.conf.
# if SMTP_URL is set we send through curl, otherwise we try
# the local mail programs.
CONF_FILE="${PRAGMATA_CONF:-$HOME/.pragmata.conf}"
SMTP_URL="" SMTP_USER="" SMTP_PASS="" MAIL_FROM=""
# shellcheck disable=SC1090
[[ -r "$CONF_FILE" ]] && . "$CONF_FILE"
MAIL_ERR="" MAIL_VIA=""

# send_mail <to> <subject> <body>  (on failure MAIL_ERR has the reason)
send_mail() {
    local to="$1" subject="$2" body="$3" from out rc m
    from="${MAIL_FROM:-${SMTP_USER:-pragmata@$HOST}}"
    MAIL_ERR=""; MAIL_VIA=""

    # smtp through curl, no local mail server needed
    if [[ -n "$SMTP_URL" ]]; then
        MAIL_VIA="SMTP server $SMTP_URL"
        if ! command -v curl >/dev/null 2>&1; then
            MAIL_ERR="SMTP is configured but 'curl' is not installed."; return 1
        fi
        out=$(printf 'From: %s\nTo: %s\nSubject: %s\nDate: %s\nContent-Type: text/plain; charset=UTF-8\n\n%s\n' \
                "$from" "$to" "$subject" "$(date -R)" "$body" \
            | curl -sS --ssl-reqd --connect-timeout 15 --max-time 60 --url "$SMTP_URL" \
                --mail-from "$from" --mail-rcpt "$to" ${SMTP_USER:+--user "$SMTP_USER:$SMTP_PASS"} -T - 2>&1)
        rc=$?
        if (( rc == 67 )); then
            MAIL_ERR="Login denied (curl error 67): the server rejected the username/password."$'\n\n'"Gmail: use a 16-character App Password (not your normal password) and your full address as username."$'\n'"Outlook/Office 365: SMTP login may be disabled for the account."$'\n'"Fix it in menu 7 > Configure SMTP."
            return 1
        fi
        (( rc != 0 )) && { MAIL_ERR="${out:-curl failed with exit code $rc}"; return 1; }
        return 0
    fi

    # local mail command, only works if postfix or similar is set up
    for m in mail mailx s-nail; do
        command -v "$m" >/dev/null 2>&1 || continue
        MAIL_VIA="local '$m' command"
        out=$(printf '%s\n' "$body" | "$m" -s "$subject" "$to" 2>&1); rc=$?
        (( rc != 0 )) && { MAIL_ERR="${out:-'$m' failed with exit code $rc}"; return 1; }
        if ! command -v sendmail >/dev/null 2>&1 && [[ ! -x /usr/sbin/sendmail ]]; then
            MAIL_ERR="'$m' is installed but no mail server (postfix/sendmail/msmtp) is behind it, so nothing was delivered. Use menu 7 to configure SMTP."
            return 1
        fi
        return 0
    done

    MAIL_ERR="No way to send email: no mail program is installed and SMTP is not configured. Use menu 7."
    return 1
}

email_status() {
    if [[ -n "$SMTP_URL" ]]; then echo "SMTP via $SMTP_URL as ${SMTP_USER:-anonymous}"
    elif command -v mail >/dev/null 2>&1 || command -v mailx >/dev/null 2>&1; then echo "local mail command (needs a local mail server)"
    else echo "NOT CONFIGURED - no mail program and no SMTP"; fi
}

# dashboard
dashboard() {
    local up disk users zomb load fd="" fz=""
    up=$(uptime -p 2>/dev/null | sed 's/^up //'); [[ -z "$up" ]] && up="n/a"
    disk=$(df -P / 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}')
    users=$(who 2>/dev/null | wc -l | tr -d ' ')
    zomb=$(ps -eo stat= 2>/dev/null | grep -c '^Z')
    load=$(cut -d' ' -f1-3 /proc/loadavg 2>/dev/null); [[ -z "$load" ]] && load="n/a"
    [[ "$disk" =~ ^[0-9]+$ ]] && (( disk >= 80 )) && fd=" @@ALERT@@"
    (( zomb > 0 )) && fz=" @@ALERT@@"
    printf 'Host: %s     Uptime: %s\nLoad: %s     Users logged in: %s\nDisk /: %s%%%s     Zombies: %s%s' \
        "$HOST" "$up" "$load" "$users" "${disk:-n/a}" "$fd" "$zomb" "$fz"
}

# 1. disk alert
task_disk_alert() {
    local threshold partition email usage ts out
    ui_input "Alert threshold (% used):" "80" || return; threshold="$INPUT"
    ui_input "Partition / mount point to monitor:" "/" || return; partition="$INPUT"
    ui_input "Send alert email to (leave blank for none):" "$DEFAULT_EMAIL" || return; email="$INPUT"

    if ! [[ "$threshold" =~ ^[0-9]+$ ]] || (( threshold < 1 || threshold > 100 )); then
        ui_show "Disk Usage Alert" "@@ERROR@@ Invalid threshold: '$threshold'. Enter a number from 1 to 100."; return
    fi

    usage=$(df -P "$partition" 2>/dev/null | awk 'NR==2 {print $5}' | sed 's/%//')
    ts=$(now)
    if ! [[ "$usage" =~ ^[0-9]+$ ]]; then
        log_to "$DISK_LOG" "$ts | ERROR: Invalid disk usage value retrieved for $partition."
        ui_show "Disk Usage Alert" "@@ERROR@@ Could not read disk usage for '$partition'."; return
    fi

    out="Partition : $partition
Usage     : ${usage}%
Threshold : ${threshold}%
"
    if (( usage > threshold )); then
        out+=$'\n@@ALERT@@ Usage exceeds the threshold.\n'
        if [[ -n "$email" ]]; then
            if send_mail "$email" "Disk Usage Alert on $HOST" \
                "$(printf 'Warning: Disk usage on %s has exceeded %s%%.\n\nHostname : %s\nTimestamp: %s\nUsage    : %s%%\n\nPlease take necessary action.' \
                    "$partition" "$threshold" "$HOST" "$ts" "$usage")"; then
                out+="Email sent to $email via $MAIL_VIA."$'\n'
            else
                out+="@@ERROR@@ Email failed: $MAIL_ERR"$'\n'
            fi
        fi
        log_to "$DISK_LOG" "$ts | Usage: ${usage}% | Threshold: ${threshold}% | Alert Sent"
    else
        out+=$'\n@@OK@@ Usage is within the threshold.\n'
        log_to "$DISK_LOG" "$ts | Usage: ${usage}% | Threshold: ${threshold}% | No Alert"
    fi
    ui_show "Disk Usage Alert" "$out"$'\n'"Log: $DISK_LOG"
}

# 2. archiver
task_archiver() {
    local src dst days ts count=0 skipped=0 file rel dest rsrc rdst
    local files=()
    ui_dir "Select the SOURCE directory" "$HOME" || return; src="${DIR%/}"
    ui_dir "Select the ARCHIVE directory (destination)" "$HOME" || return; dst="${DIR%/}"
    ui_input "Archive files older than (days):" "30" || return; days="$INPUT"
    ts=$(now)

    if ! [[ "$days" =~ ^[0-9]+$ ]]; then ui_show "File Archiver" "@@ERROR@@ Invalid number of days: '$days'."; return; fi
    if [[ ! -d "$src" ]]; then
        log_to "$ARCHIVER_LOG" "$ts | ERROR: Source directory does not exist: $src"
        ui_show "File Archiver" "@@ERROR@@ Source directory does not exist:"$'\n'"$src"; return
    fi

    rsrc=$(realpath "$src"); rdst=$(realpath -m "$dst")
    if [[ "$rdst" == "$rsrc" || "$rdst" == "$rsrc"/* ]]; then
        ui_show "File Archiver" "@@ERROR@@ The archive directory must not be inside the source directory."; return
    fi

    while IFS= read -r -d '' file; do files+=("$file"); done < <(find "$src" -type f -mtime +"$days" -print0)
    if (( ${#files[@]} == 0 )); then
        ui_show "File Archiver" "@@OK@@ Nothing to archive: no files older than $days days in"$'\n'"$src"; return
    fi

    ui_yesno "Move ${#files[@]} file(s) older than $days days"$'\n'"from: $src"$'\n'"to:   $dst"$'\n\n'"Proceed?" || return
    mkdir -p "$dst" || { ui_show "File Archiver" "@@ERROR@@ Could not create archive directory: $dst"; return; }

    for file in "${files[@]}"; do
        rel="${file#"$src"/}"
        dest="$dst/$rel"
        mkdir -p "$(dirname "$dest")"
        if mv -n -- "$file" "$dest" && [[ ! -e "$file" ]]; then
            log_to "$ARCHIVER_LOG" "$ts | Archived: $file -> $dest"; count=$((count + 1))
        else
            log_to "$ARCHIVER_LOG" "$ts | Skipped (exists/error): $file"; skipped=$((skipped + 1))
        fi
    done
    log_to "$ARCHIVER_LOG" "$ts | Archival run completed. Archived: $count, Skipped: $skipped"

    local badge="@@OK@@ Archival complete."
    (( skipped > 0 )) && badge="@@ALERT@@ Archival finished with skipped files."
    ui_show "File Archiver" "$badge

Source  : $src
Archive : $dst
Archived: $count file(s)
Skipped : $skipped file(s)

Log: $ARCHIVER_LOG"
}

# 3. password expiry
task_password_expiry() {
    if [[ $EUID -ne 0 ]]; then
        ui_show "Password Expiry" "@@ERROR@@ This task must be run as root."$'\n\n'"Re-launch Pragmata with: sudo $0"; return
    fi
    local days_limit domain ts user uid exp exp_sec days_left out="" notified=0 mail_fail=""
    ui_input "Notify users whose password expires within (days):" "7" || return; days_limit="$INPUT"
    ui_input "Email domain for users:" "example.com" || return; domain="$INPUT"
    [[ "$days_limit" =~ ^[0-9]+$ ]] || { ui_show "Password Expiry" "@@ERROR@@ Invalid number of days."; return; }
    ts=$(now)

    while IFS=: read -r user _ uid _; do
        [[ "$uid" =~ ^[0-9]+$ ]] || continue
        (( uid >= 1000 )) && [[ "$user" != "nobody" ]] || continue

        exp=$(LC_ALL=C chage -l "$user" 2>/dev/null | awk -F: '/^Password expires/ {print $2}' | xargs)
        [[ -z "$exp" || "$exp" == "never" || "$exp" == *"must be changed"* ]] && continue
        exp_sec=$(date -d "$exp" +%s 2>/dev/null) || continue
        days_left=$(( (exp_sec - $(date +%s)) / 86400 ))

        if (( days_left >= 0 && days_left <= days_limit )); then
            if send_mail "${user}@${domain}" "Password Expiry Notice for $user" \
                "$(printf 'Dear %s,\n\nYour password will expire in %s day(s). Please change it to avoid disruption.\n\nRegards,\nAdmin' "$user" "$days_left")"; then
                log_to "$PWD_LOG" "$ts | Notified: $user | Days left: $days_left"
                out+="  $user - expires in $days_left day(s) - email sent"$'\n'
            else
                log_to "$PWD_LOG" "$ts | ERROR: could not notify $user | Days left: $days_left | $MAIL_ERR"
                out+="  $user - expires in $days_left day(s) - EMAIL FAILED"$'\n'
                mail_fail="$MAIL_ERR"
            fi
            notified=$((notified + 1))
        fi
    done < <(getent passwd)

    if (( notified == 0 )); then
        out="@@OK@@ No users with passwords expiring within $days_limit day(s)."$'\n'
    else
        out="@@ALERT@@ $notified user(s) with passwords expiring soon:"$'\n\n'"$out"
    fi
    [[ -n "$mail_fail" ]] && out+=$'\n@@ERROR@@ Email failed: '"$mail_fail"$'\n'
    ui_show "Password Expiry Notifier" "$out"$'\n'"Log: $PWD_LOG"
}

# 4. zombies
task_zombies() {
    local email ts zombies out n
    ui_input "Email alert to (leave blank for none):" "$DEFAULT_EMAIL" || return; email="$INPUT"
    ts=$(now)
    zombies=$(ps -eo pid,ppid,stat,cmd | awk '$3 ~ /^Z/')

    if [[ -n "$zombies" ]]; then
        n=$(printf '%s\n' "$zombies" | wc -l)
        { echo "$ts | Zombie Processes Found:"; echo "$zombies"; } >> "$ZOMBIE_LOG"
        out="@@ALERT@@ $n zombie process(es) found:"$'\n\n'"PID  PPID  STAT  CMD"$'\n'"$zombies"
        if [[ -n "$email" ]]; then
            if send_mail "$email" "[ALERT] Zombie Processes Detected on $HOST" \
                "$(printf 'The following zombie processes were found on %s at %s:\n\n%s' "$HOST" "$ts" "$zombies")"; then
                out+=$'\n\nEmail sent to '"$email via $MAIL_VIA."
            else
                out+=$'\n\n@@ERROR@@ Email failed: '"$MAIL_ERR"
            fi
        fi
    else
        log_to "$ZOMBIE_LOG" "$ts | No zombie processes found."
        out="@@OK@@ No zombie processes found."
    fi
    ui_show "Zombie Process Detector" "$out"$'\n\n'"Log: $ZOMBIE_LOG"
}

# 5. sessions
task_sessions() {
    local ts report
    ts=$(now)
    report=$(who | awk '{
        ip = ($NF ~ /^\(/) ? $NF : "-"
        gsub(/[()]/, "", ip)
        printf "User: %-10s | TTY: %-8s | Login: %s %s | IP: %s\n", $1, $2, $3, $4, ip
    }')
    [[ -z "$report" ]] && report="(no users currently logged in)"

    { echo "==== Session Log: $ts ===="; echo "$report"; echo ""; } >> "$SESSION_LOG"
    ui_show "User Session Logger" "@@OK@@ Sessions logged at $ts"$'\n\n'"$report"$'\n\n'"Log: $SESSION_LOG"
}

# 6. log viewer
log_lines() { [[ -f "$1" ]] && wc -l < "$1" | tr -d ' ' || echo 0; }

view_log() {   # view_log <title> <file>
    local body
    if [[ -s "$2" ]]; then
        body=$(tail -n 18 "$2")
        body=${body//ERROR/@@ERROR@@}
        body=${body//Alert Sent/@@ALERT@@ Alert Sent}
        ui_show "$1" "Latest entries from $2:"$'\n\n'"$body"
    else
        ui_show "$1" "No entries yet in $2"
    fi
}

task_logs() {
    local f all body
    while true; do
        ui_menu "Which log do you want to view?" \
            1 "Disk usage alert        ($(log_lines "$DISK_LOG") lines)" \
            2 "Old file archiver       ($(log_lines "$ARCHIVER_LOG") lines)" \
            3 "Password expiry         ($(log_lines "$PWD_LOG") lines)" \
            4 "Zombie processes        ($(log_lines "$ZOMBIE_LOG") lines)" \
            5 "User sessions           ($(log_lines "$SESSION_LOG") lines)" \
            6 "All logs - last few entries of each" \
            0 "Back" || return
        case "$CHOICE" in
            1) view_log "Disk usage alert log" "$DISK_LOG" ;;
            2) view_log "File archiver log" "$ARCHIVER_LOG" ;;
            3) view_log "Password expiry log" "$PWD_LOG" ;;
            4) view_log "Zombie process log" "$ZOMBIE_LOG" ;;
            5) view_log "User session log" "$SESSION_LOG" ;;
            6) all=""
               for f in "$DISK_LOG" "$ARCHIVER_LOG" "$PWD_LOG" "$ZOMBIE_LOG" "$SESSION_LOG"; do
                   if [[ -s "$f" ]]; then body=$(grep -v '^$' "$f" | tail -n 3); else body="(no entries yet)"; fi
                   all+="== $(basename "$f")"$'\n'"$body"$'\n'
               done
               ui_show "All logs" "${all//ERROR/@@ERROR@@}" ;;
            0) return ;;
        esac
    done
}

# 7. email setup
task_email() {
    local to host port user pass from provider
    while true; do
        ui_menu "Email status: $(email_status)"$'\n'"Settings file: $CONF_FILE" \
            1 "Send a test email" \
            2 "Configure SMTP (Gmail, Outlook, other)" \
            3 "Remove saved SMTP settings" \
            0 "Back" || return
        case "$CHOICE" in
            1)
                ui_input "Send test email to:" "$DEFAULT_EMAIL" || continue; to="$INPUT"
                [[ -z "$to" ]] && continue
                if send_mail "$to" "Test email from $HOST" "This is a test message from $APP_TITLE on $HOST, sent $(now)."; then
                    ui_show "Email test" "@@OK@@ Message handed off to $MAIL_VIA."$'\n\n'"To: $to"$'\n\n'"Check the inbox (and spam folder)."
                else
                    ui_show "Email test" "@@ERROR@@ Could not send email."$'\n\n'"Method: ${MAIL_VIA:-none}"$'\n'"Reason: $MAIL_ERR"
                fi ;;
            2)
                ui_menu "Pick your email provider:" \
                    1 "Gmail (needs an App Password, not your normal password)" \
                    2 "Outlook / Office 365" \
                    3 "Other SMTP server" \
                    0 "Cancel" || continue
                provider="$CHOICE"
                case "$provider" in
                    1) host="smtp.gmail.com";     port=465 ;;
                    2) host="smtp.office365.com"; port=587 ;;
                    3) host="";                   port=587 ;;
                    *) continue ;;
                esac
                ui_input "SMTP server host:" "$host" || continue; host="$INPUT"
                ui_input "SMTP port (465 = SSL, 587 = STARTTLS):" "$port" || continue; port="$INPUT"
                ui_input "SMTP username (usually your full email address):" "${SMTP_USER:-}" || continue; user="$INPUT"
                ui_password "SMTP password / app password" || continue; pass="$INPUT"
                [[ "$provider" == 1 ]] && pass="${pass// /}"      # google shows app passwords with spaces
                ui_input "Send as (From address):" "${MAIL_FROM:-$user}" || continue; from="$INPUT"
                if [[ -z "$host" || ! "$port" =~ ^[0-9]+$ ]]; then
                    ui_show "Email setup" "@@ERROR@@ Host and a numeric port are required."; continue
                fi
                if [[ "$port" == 465 ]]; then SMTP_URL="smtps://$host:$port"; else SMTP_URL="smtp://$host:$port"; fi
                SMTP_USER="$user"; SMTP_PASS="$pass"; MAIL_FROM="$from"
                ( umask 077
                  printf 'SMTP_URL=%q\nSMTP_USER=%q\nSMTP_PASS=%q\nMAIL_FROM=%q\n' \
                      "$SMTP_URL" "$SMTP_USER" "$SMTP_PASS" "$MAIL_FROM" > "$CONF_FILE" )
                ui_show "Email setup" "@@OK@@ SMTP settings saved to"$'\n'"$CONF_FILE"$'\n\n'"Use 'Send a test email' to confirm they work." ;;
            3)
                if ui_yesno "Delete saved SMTP settings?"; then
                    rm -f "$CONF_FILE"; SMTP_URL="" SMTP_USER="" SMTP_PASS="" MAIL_FROM=""
                    ui_show "Email setup" "@@OK@@ SMTP settings removed."
                fi ;;
            0) return ;;
        esac
    done
}

# main
main() {
    while true; do
        ui_menu "$(dashboard)"$'\n\n'"Select the task you want to run:" \
            1 "Disk usage alert - check a partition against a limit" \
            2 "Old file archiver - move old files to an archive" \
            3 "Password expiry notifier - warn users (needs root)" \
            4 "Zombie process detector - find defunct processes" \
            5 "User session logger - record who is logged in" \
            6 "Log viewer - read the latest log entries" \
            7 "Email setup & test - fix or check email sending" \
            0 "Exit" || break

        case "$CHOICE" in
            1) task_disk_alert ;;
            2) task_archiver ;;
            3) task_password_expiry ;;
            4) task_zombies ;;
            5) task_sessions ;;
            6) task_logs ;;
            7) task_email ;;
            0|q|Q) break ;;
            *) ui_show "$APP_TITLE" "@@ERROR@@ Invalid choice: $CHOICE" ;;
        esac
    done
    [[ "$UI" == text ]] && echo "Goodbye."
    exit 0
}

main
