# Pragmata

**A Bash-based Linux system monitoring and utility toolkit.**

Pragmata is a menu-driven Bash script that brings together useful Linux system administration and monitoring tasks in one place.

## Features

Pragmata includes seven utilities:

1. **Disk Usage Alert** – Monitor disk space and identify storage usage issues.
2. **Old File Archiver** – Find and archive files older than a specified number of days.
3. **Password Expiry Notifier** – Check user password expiry information and send notifications.
4. **Zombie Process Detector** – Identify zombie processes running on the system.
5. **User Session Logger** – Record and view user login session information.
6. **Log Viewer** – View Pragmata activity logs.
7. **Email / SMTP Setup** – Configure and test email notifications.

## Requirements

- Linux operating system
- Bash
- Standard Linux system utilities

Optional dependencies:

- `zenity` – Graphical interface
- `whiptail` – Terminal-based menu interface
- `dialog` – Terminal dialog interface
- `curl` or a local mail utility – Email notifications

Some features require root privileges.

## Getting Started

Clone the repository:

```bash
git clone https://github.com/Concealed1/Pragmata.git
cd Pragmata
```

Make the script executable:

```bash
chmod +x Pragmata.sh
```

Run Pragmata:

```bash
./Pragmata.sh
```

## Configuration

Pragmata stores its configuration in:

```text
~/.pragmata.conf
```

Email notifications can be configured using SMTP settings through the application.

**Keep this configuration file private.** It may contain email credentials and should never be committed to GitHub.

## Project Structure

```text
Pragmata/
├── pragmata.sh
├── README.md
└── .gitignore
```

## Platform

Designed for Linux systems.