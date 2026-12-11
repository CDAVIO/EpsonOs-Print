<p align="center">
  <img src="docs/images/icon.png" width="160" alt="EpsonOs Print icon">
</p>

<h1 align="center">EpsonOs Print</h1>

<p align="center">
  <b>Scan, copy and print with an Epson printer on MacBook, Mac mini and iMac.</b><br>
  Free. Not for sale. No account. Made by CDAV.IO.
</p>

<p align="center">
  <img src="docs/images/demo.gif" width="820" alt="EpsonOs Print: scan, copy, print and history">
</p>

---

## What it is

Epson has no simple scan and copy app for many printers on the Mac.
EpsonOs Print is one small Mac app that does the daily jobs:

| Job | What you get |
| --- | --- |
| **Scan** | Save paper as **PDF** or **JPG**. Many pages in one PDF. |
| **Copy** | Copy in **black and white** or in **color**. ID card: both sides on one page. |
| **Print** | Print a PDF or a picture, black and white or color. |
| **Queue** | See what waits to print. Stop one job or all jobs. |
| **History** | A list of everything you scanned, copied and printed. |
| **Printer** | Status, ink levels (if the printer reports them), system settings, test page. |

It is a real Mac app. It is not a web page. It needs no login and no internet.

> **This app is free.** It is not for sale. Nobody should ask you to pay for it.

---

## Before you install: set up the printer with Epson

EpsonOs Print does not replace the Epson setup. It does not connect the printer to Wi-Fi and it does not install a driver.
Set up the printer with the official Epson software first. Install EpsonOs Print only when the printer already works.

Follow the steps in this order:

| Step | What you do | Where |
| --- | --- | --- |
| **1** | Download the Epson software for **Mac** | The official Epson website |
| **2** | Connect the printer to your **Wi-Fi** | The Epson installer |
| **3** | Print one page to check the connection | Any Mac app |
| **4** | Install **EpsonOs Print** | Terminal, one line from this page |

### Step 1: Download the Mac software from Epson

Use only the official Epson websites. The download is free.

| Website | Use it for |
| --- | --- |
| https://epson.sn | Epson Setup Navi, the Epson setup page for a new printer |
| https://epson.com/Support/sl/s | Epson Support, United States |
| https://www.epson.eu/en_EU/support | Epson Support, Europe |

1. Open one of the websites above in your browser.
2. Type the model name of your printer in the search field, for example `L3251`. The model name is printed on the front of the printer.
3. Choose **macOS** as the operating system. Download the Mac version only.
4. Download the software that Epson lists for your model and open it.

You do not need an Epson account to use EpsonOs Print.

### Step 2: Connect the printer to Wi-Fi

1. Turn the printer on and keep it near your Wi-Fi router.
2. Follow the steps of the Epson installer. It connects the printer to your Wi-Fi network.
3. Use the same Wi-Fi network for the Mac and the printer.
4. Open **System Settings > Printers & Scanners**. Your printer must be in the list. If it is not there, press **Add Printer, Scanner or Fax** and choose it.

On the Epson L3250 / L3251 the Wi-Fi light on the printer stays on, without blinking, when the connection is complete.

### Step 3: Check that the printer works

Print one page from any Mac app, for example **TextEdit** or **Preview**.

- The page prints: the setup is **complete**. Continue with the next section.
- The page does not print: repeat step 2 or use Epson Support. EpsonOs Print cannot repair the Wi-Fi connection of the printer.

### Who does what

| Task | Epson software | EpsonOs Print |
| --- | --- | --- |
| Connect the printer to Wi-Fi | Yes | No |
| Install the printer driver | Yes | No |
| Scan to PDF and JPG, auto crop | | Yes |
| Copy, print, queue, history | | Yes |

---

## Install

Do this after the printer is connected and prints (see the section above).

Open the **Terminal** app, paste this line and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/CDAVIO/EpsonOs-Print/main/install.sh | bash
```

That is all. The app is now in your **Applications** folder and it opens by itself.

- No password is asked.
- The installer checks that the download is complete and unchanged before it installs.
- To update later, run the same line again.

### First start

1. macOS asks: *"EpsonOs Print would like to find devices on your local network"*. Press **Allow**. The app needs this to reach the printer.
2. Look at the top right of the window. When it says **Printer Ready** and **Scanner Ready** with green dots, you can start.

If the dots are not green, the printer is not set up yet. Go back to [Before you install](#before-you-install-set-up-the-printer-with-epson).

---

## How to use it

The menu is at the bottom of the window.

### Scan

<img src="docs/images/scan.png" width="760" alt="Scan page">

1. Put the paper **face down** on the glass, in the corner with the arrow. Close the cover.
2. Choose **PDF**, **JPG** or **Both (PDF + JPG)**, color or black and white, quality and size.
3. Leave **Crop** on **Auto** if the paper is smaller than the glass. Choose **Off** to keep the whole page.
4. Press **Scan**.

While the scanner works you see the progress and a **Stop** button.

<img src="docs/images/scan-working.png" width="760" alt="Scanning in progress">

5. For more pages, change the paper and press **Scan next page**.
6. Press **Save**. The file goes to your Desktop (you can change the folder in Settings).
   With **Both** you get one PDF and one JPG for each page, with the same name.

<img src="docs/images/scan-pages.png" width="760" alt="Scanned pages ready to save">

#### Auto crop and the crop editor

With **Crop: Auto** the app finds the paper on the glass, makes it straight and cuts away the empty part.
A full page of text is left as it is.

Press **Crop** under a page to change it yourself:

- Drag the corners or the sides of the frame.
- **Auto** finds the paper again. **Full page** keeps the whole scan.
- **Turn left** and **Turn right** turn the page a quarter.
- **Straighten** turns it a little, for a crooked page.

The scanned picture is kept until you save, so you can change the crop as many times as you want.

<img src="docs/images/crop.png" width="760" alt="Crop editor with a frame around the paper">

Auto crop needs to see the edge of the paper. White paper on the white cover has no clear edge. Then use the crop editor.

A green box means **complete**. It shows the file name and has a **Show in Finder** button.

<img src="docs/images/scan-complete.png" width="760" alt="Scan complete">

### Copy

<img src="docs/images/copy.png" width="760" alt="Copy page">

1. Put the paper on the glass. Close the cover.
2. Choose how many copies.
3. Press **Copy black and white** (uses only black ink) or **Copy color**.

**ID card:** choose *ID card, 2 sides on 1 page*. The app scans side 1, asks you to turn the card over, scans side 2 and prints both on one sheet.

<img src="docs/images/copy-id-card.png" width="760" alt="ID card copy asks to turn the card over">

### Print

<img src="docs/images/print.png" width="760" alt="Print page">

Drop a PDF or a picture on the window, or press **Choose file**. Then press **Print black and white** or **Print color**.

### Queue

<img src="docs/images/queue.png" width="760" alt="Print queue">

Shows the pages that wait to be printed. Press **Stop** to cancel one, or **Stop all**.

### History

<img src="docs/images/history.png" width="760" alt="History page">

Every scan, copy and print is listed with date and result:

- green **Complete**
- red **Error**, with the reason
- gray **Stopped**

For scans you can open the file or show it in Finder. The list stays on your Mac. **Clear history** empties the list and never deletes your files.

### Printer

<img src="docs/images/printer.png" width="760" alt="Printer page">

Status, ink levels, shortcuts to the macOS printer and sharing settings, and a test page.
Many ink tank printers do not report ink levels over the network. Then the app tells you to look at the tanks.

### Settings

<img src="docs/images/settings.png" width="760" alt="Settings page">

The app works without changing anything here. You can choose another printer or scanner, another folder for scans, or type the printer address if it is not found by itself.

### When something goes wrong

A red box means **error**. It says what happened and what to do, step by step, and has a **Try again** button.

<img src="docs/images/error.png" width="760" alt="Error message with steps">

### Light and dark

The app follows the look of your Mac, light or dark. On macOS 26 and newer it uses the glass design of the system.

<img src="docs/images/dark-scan.png" width="760" alt="Dark mode">

---

## Colors mean something

| Color | Meaning |
| --- | --- |
| Green | Complete, ready |
| Red | Error, or something to avoid |
| Black, white, gray | Everything else |

---

## Which printers work

| Printer | Status |
| --- | --- |
| **Epson L3250 / L3251** | Tested on the real printer: scan to JPG and PDF, copy, print, queue, stop. |
| Other Epson models with network scanning (EcoTank L and ET series, Expression XP, WorkForce WF) | Should work. They use the same Epson network scan language. Tested with simulated scanners, not on real hardware. |
| Printers of other brands with AirScan | Should work for scanning through AirScan (eSCL). |
| Printing | Works with any printer that is added in macOS. |

The app scans from the **glass** (flatbed). The automatic paper feeder is not used.
The printer must be on the same Wi-Fi or cable network as the Mac. USB scanning is not supported.

If your model does not work, the app shows a clear message. It never changes anything on the printer.

---

## How it works

<img src="docs/images/how-it-works.svg" width="820" alt="The Mac talks to the printer on the local network">

- **Scan:** the app finds the printer on your network and speaks the Epson network scan language (ESC/I-2) directly. If the printer does not answer in that language, it tries AirScan (eSCL).
- **Print and copy:** the app hands a PDF to the macOS print system, the same one every Mac app uses. For black and white it asks the Epson driver for grayscale, so only black ink is used.
- EpsonOs Print installs no driver and changes no system file. The driver comes from the Epson setup that you did first.

---

## Privacy and security

- No internet use. No account. No tracking. No ads.
- Scans are saved only where you choose.
- The history holds file names and dates only, never the pictures.
- The app never starts head cleaning or other maintenance.

Details and how to report a security problem: [SECURITY.md](SECURITY.md)

---

## Problems and answers

| Problem | What to do |
| --- | --- |
| **Scanner: Searching** does not change | Check that the printer is on and on the same Wi-Fi as the Mac. Open *System Settings > Privacy & Security > Local Network* and turn on **EpsonOs Print**. |
| *Scanner not found* | Open Settings in the app and type the printer address (for example `192.168.1.20`). You find it on the printer's network status sheet or in your router. |
| *The scanner is busy* | Wait until the printer stops moving, or until another phone or computer finishes scanning. Press **Try again**. |
| **Printer: Not added** | Open *System Settings > Printers & Scanners > Add Printer, Scanner or Fax* and choose your printer. If it is not in the list, do the Epson setup first: [Before you install](#before-you-install-set-up-the-printer-with-epson). |
| The printer was never connected to Wi-Fi | Download the Mac software from the official Epson website and connect the printer first: [Before you install](#before-you-install-set-up-the-printer-with-epson). |
| **Printer: Paused** | Open **Queue** in the app and press **Resume**. |
| macOS says the app cannot be opened | This happens when the app was downloaded by hand in a browser. Install with the Terminal line above instead. |

---

## Remove the app

```bash
curl -fsSL https://raw.githubusercontent.com/CDAVIO/EpsonOs-Print/main/install.sh | bash -s -- --uninstall
```

Your scanned files are never touched.

---

## Build it yourself

You need a Mac with Xcode 26 or newer.

```bash
git clone https://github.com/CDAVIO/EpsonOs-Print.git
```

```bash
cd EpsonOs-Print && swift test && ./scripts/build-app.sh
```

The app is written to `build/EpsonOs Print.app`.

| Folder | What is inside |
| --- | --- |
| `Sources/EpsonPrintCore` | Scanner protocols (ESC/I-2, eSCL), printer discovery, PDF writer, print service |
| `Sources/EpsonPrint` | The SwiftUI app |
| `Tests` | Tests with simulated Epson and AirScan scanners |
| `scripts` | Build script, icon and GIF makers |

Requirements to run: macOS 13 or newer, Apple silicon or Intel.

---

## Free, and protected

This project is free and stays free. You may use it, fork it and star it.

| Allowed | Not allowed |
| --- | --- |
| Use it for free | Sell it, or any part of it |
| Fork it and star it | Put it in a paid product or service |
| Read and change the code for your own non-commercial use | Remove the name CDAV.IO, the copyright line or the GitHub link |
| Share it for free with the license inside | Present a copy as your own work or as the official app |

The only official source is this repository: https://github.com/CDAVIO/EpsonOs-Print

Plain summary: [NOTICE.md](NOTICE.md). Legal text: [LICENSE](LICENSE) (PolyForm Noncommercial License 1.0.0).
The app comes without warranty.

---

## Trademarks

EpsonOs Print is an independent project by CDAV.IO.
It is **not made by, connected to or approved by Seiko Epson Corporation or Apple Inc.**

EPSON, EcoTank, Expression and WorkForce are trademarks of Seiko Epson Corporation.
Apple, the Apple logo, Mac, MacBook, Mac mini, iMac, macOS and AirPrint are trademarks of Apple Inc.

---

<p align="center">EpsonOs Print v1.2 &nbsp;·&nbsp; Copyright &copy; 2026 CDAV.IO &nbsp;|&nbsp; <a href="https://github.com/CDAVIO/EpsonOs-Print">GitHub</a></p>
