# LMS View for macOS

A native macOS client for **LearningX 2.0** (Canvas-based) learning management systems used by many universities in Korea.
It gathers courses, to-dos, attendance, lecture videos, grades, announcements and the inbox into one app, and ships with a built-in **MCP server** so AI agents can work with your LMS through the app.

Built with SwiftUI for macOS 14 Sonoma or later. A Windows version is available at [LMSView-WinUI](https://github.com/mint3100/LMSView-WinUI).

> This is an unofficial project. It is not affiliated with or endorsed by Instructure (Canvas), Xinics (LearningX) or any university.

## Features

- **One-time sign-in** – pick your school from the official LearningX school list and sign in to the LMS once in the in-app browser. The app creates a Canvas API token and connects LearningX automatically. Manual token entry is available in developer mode.
- **Automatic session renewal** – the LearningX session (to-dos, attendance, video progress) is renewed in the background with the API token, so you don't have to sign in again. If renewal fails, you get a notification that opens the sign-in window.
- **Dashboard** – upcoming deadlines, missing submissions, new announcements, attendance rate and per-course summaries.
- **Courses** – overview and syllabus, announcements, assignments, modules, attendance, files, quizzes, discussions (with replies), pages and grades, including a what-if grade calculator.
- **Attendance & lecture videos** – per-week attendance status, lectures you still need to watch with live countdowns, video progress, playback in the official player (progress counts toward attendance) or a built-in player (0.75–2×, full screen, picture-in-picture), and video downloads.
- **Calendar & inbox** – agenda view, `.ics` export, Apple Calendar subscription (`webcal://`) or a copyable feed URL, and the Canvas inbox with replies.
- **Notifications** – deadlines within 24 hours, optional reminders before deadlines, new announcements and grades, late/absent attendance changes, and sign-out alerts.
- **Menu bar** – upcoming deadlines with countdowns; keep running from the menu bar after closing the window. Optional open at login, starting in the menu bar only.
- **Themes** – system/light/dark, accent colour, background image, and shareable `.lvtheme` theme files compatible with the Windows version.
- **Languages** – 한국어, English, 日本語, 简体中文 (Settings → General → Display language).
- **MCP server** – 41 tools over stdio, using the token and session already registered in the app.

## Download

Prebuilt builds are available on the [Releases](../../releases) page as `LMS-View-<version>.dmg`.

Open the disk image and drag **LMS View** into **Applications**.

The app is not notarized by Apple, so macOS blocks it on first launch. To open it:

- Control-click (or right-click) **LMS View** in Applications and choose **Open**, then confirm; or
- open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.

Alternatively, remove the quarantine flag from Terminal:

```bash
xattr -dr com.apple.quarantine "/Applications/LMS View.app"
```

Keep the app in **Applications**. macOS does not allow notifications for apps run from temporary folders.

## Getting started

1. Choose your school from the list (or enter your LMS address if it isn't listed).
2. Click **Sign in to LMS** and sign in with your school account in the window that opens.
3. When sign-in finishes, the app creates an API token and connects LearningX. The token appears as **LMS View (macOS)** under **Account → Settings → Approved Integrations** in your LMS, and you can delete it there at any time.

If your school doesn't allow apps to create tokens, turn on **Settings → General → Developer mode** and paste a token you created yourself.

## Building from source

Requirements: macOS 14 or later and a recent Xcode with the macOS 14 SDK or later.

1. Open `LearningXViewer.xcodeproj` in Xcode.
2. Select the `LearningXViewer` scheme and **My Mac**, then build and run (⌘R). The built app is named **LMS View**.

The project is signed with **Sign to Run Locally**, so no developer account is needed. To sign with your own team, set it under **Signing & Capabilities**.

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). After adding or removing files, run:

```bash
xcodegen generate
```

## MCP server

Running the app's executable with `--mcp` starts an MCP server over stdio, without a window. It uses the token and LearningX session already registered in the app. When a tool needs a window (sign-in, video player), it asks the running app, or launches it.

**Settings → Agents** shows the exact command for your installation and can add the server to Claude Desktop for you.

```bash
claude mcp add learningx --scope user -- "/Applications/LMS View.app/Contents/MacOS/LMS View" --mcp
```

For other MCP clients: command `/Applications/LMS View.app/Contents/MacOS/LMS View`, argument `--mcp`, transport `stdio`.

| Area | Tools |
|---|---|
| Basics | `get_profile`, `list_courses`, `search` |
| To-dos & deadlines | `get_upcoming_deadlines`, `get_learningx_todos`, `list_learningx_terms`, `select_learningx_term` |
| Assignments & quizzes | `list_assignments`, `get_assignment`, `list_quizzes`, `get_quiz` |
| Announcements & discussions | `list_announcements`, `get_announcement`, `list_discussions`, `get_discussion` |
| Course content | `list_modules`, `list_pages`, `get_page`, `get_syllabus` |
| Files | `list_files`, `download_file`, `download_course_files`, `get_file_downloads` |
| Grades | `get_grades`, `calculate_grade` |
| Attendance & videos | `get_attendance`, `get_video_progress`, `list_lecture_videos`, `download_lecture_video`, `get_video_downloads`, `cancel_video_download`, `open_lecture_video` |
| Calendar | `list_calendar_events`, `export_calendar` |
| Inbox | `list_conversations`, `get_conversation`, `reply_conversation` |
| App | `get_settings`, `update_settings`, `open_in_app`, `open_learningx_login` |

`reply_conversation` sends a real message, and the download tools save files to your Mac. Tool output is in Korean.

## Data and privacy

Everything stays on your Mac:

| Item | Location |
|---|---|
| Tokens | `~/Library/Application Support/LearningXViewer/credentials.json` (permissions `600`, readable only by your user account) |
| School list cache, theme background | `~/Library/Application Support/LearningXViewer/` |
| Offline cache | `~/Library/Application Support/LearningXViewer/Cache/` |
| Settings | the `com.mint.lmsView` user defaults (shared by the app and the MCP server) |
| In-app browser sign-in data | WebKit's default website data store |
| Downloaded files and videos | `~/Downloads/LearningX/` (configurable) |

The app talks only to your school's LMS, LearningX and lecture-content servers, and fetches the public LearningX school list.
Your password is never stored. Signing out deletes the saved tokens, cache and in-app browser sign-in data, and resets all settings (downloaded files are kept).

## Project layout

| Folder | Contents |
|---|---|
| `LearningXViewer/App` | App entry point, windows, menu bar |
| `LearningXViewer/Core` | LMS / LearningX API client, models, app state, sign-in and session renewal, themes, localisation |
| `LearningXViewer/MCP` | MCP server (JSON-RPC over stdio) and tools |
| `LearningXViewer/Views` | Screens |
| `LearningXViewer/Resources` | UI translations (`en`, `ja`, `zh`; Korean is the source language) and a small built-in game |

## License

[MIT](LICENSE)
