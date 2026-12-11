# Security

## Supported version

Only the latest release gets fixes. Please update before you report a problem.

## How to report a security problem

Do not write about it in public.

1. Open the **Security** tab of this repository.
2. Press **Report a vulnerability**.
3. Describe what you found and how to repeat it.

The report is private. Only the maintainer can read it. You get an answer there.

## What the app does and does not do

| Topic | Behaviour |
| --- | --- |
| Internet | The app does not use the internet. The only link is the GitHub button, which opens your browser. |
| Local network | The app talks only to your printer, on your own Wi-Fi or cable network. |
| Accounts | No account, no login, no password. |
| Tracking | No analytics, no telemetry, no ads. |
| Scanned files | Saved only in the folder you choose. The default is the Desktop. |
| History | A list of file names and dates in `~/Library/Application Support/EpsonOs Print/history.json`. It never holds the scanned pictures. It never leaves the Mac. |
| Print jobs | Sent through the macOS print system. Temporary files are deleted right after they are handed over. |
| Admin rights | Never needed. The installer does not use `sudo` and never asks for a password. |
| Printer maintenance | The app never starts head cleaning or any other maintenance. |

## How the installer protects you

- It downloads only from this repository, over HTTPS.
- It compares the SHA-256 checksum of the download with the one published in the release.
- It checks that the download really is EpsonOs Print and that its signature is intact.
- If any check fails, nothing is installed.

## Protection against misuse

- The license forbids selling the app and forbids removing the CDAV.IO credit. See [NOTICE.md](NOTICE.md).
- The full dated history of this repository is the proof of authorship.
- The only official download is the Releases page of this repository. Do not install copies from other places.

## Repository protection

- The `main` branch cannot be force-pushed or deleted.
- Secret scanning and push protection are on.
- Private vulnerability reporting is on.
- Every push is built and tested automatically.
