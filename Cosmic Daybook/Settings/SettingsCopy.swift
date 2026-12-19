import Foundation

// MARK: - Settings Copy

/// The one name for every card Settings shows, and the words search finds it by.
///
/// A pane builds its cards from these (`SettingsGroup(.iCloud) { … }`) and the
/// sidebar's search reads the same list, so a card's title and its search entry
/// can't drift apart. When a card gains a control, add the control's label to
/// that card's `keywords`.
enum SettingsCopy { // swiftlint:disable:this type_body_length

    enum Group: String, CaseIterable, Identifiable, Hashable {
        // School year
        case schoolYearStart
        case daysOff
        case newYear
        // Up next
        case notesForClaude
        case upNext
        case upNextMoreRules
        case upNextExceptions
        case upNextSubjects
        case upNextNotALesson
        case meetings
        // Schedules
        case schoolDay
        case weeklyBlocks
        case oneDayChanges
        // Classroom
        case classroomSharing
        // Look and feel, then its messages
        case ageIndicators
        case quickCapture
        case attendanceEmail
        // Add-ons
        case jewishSchool
        case mergedClasses
        // Connections
        case siri
        case appleCalendar
        case tide
        case claudeDesktop
        case albums
        // Sync and backup, then what sits under its Advanced and troubleshooting
        case iCloud
        case backups
        case syncHistory
        case backupSchedule
        case settingsTransfer
        case maintenance
        case cleanUp
        case libraryCheck

        var id: String { rawValue }

        /// The scroll target search jumps to.
        var anchorID: String { "settings.group.\(rawValue)" }

        var category: SettingsCategory {
            switch self {
            case .schoolYearStart, .daysOff, .newYear: return .schoolYear
            case .notesForClaude, .upNext, .upNextMoreRules, .upNextExceptions, .upNextSubjects, .upNextNotALesson,
                 .meetings:
                return .upNext
            case .schoolDay, .weeklyBlocks, .oneDayChanges: return .schedules
            case .classroomSharing: return .classroom
            case .ageIndicators, .quickCapture, .attendanceEmail:
                return .lookAndFeel
            case .jewishSchool, .mergedClasses: return .addOns
            case .siri, .appleCalendar, .tide, .claudeDesktop, .albums:
                return .intelligence
            case .iCloud, .backups, .syncHistory, .backupSchedule, .settingsTransfer, .maintenance, .cleanUp,
                 .libraryCheck:
                return .syncBackup
            }
        }

        var title: String {
            switch self {
            case .schoolYearStart: return "School year"
            case .daysOff: return "Days off"
            case .newYear: return "New year"
            case .upNext: return "The basics"
            case .upNextMoreRules: return "More rules"
            case .upNextExceptions: return "Special cases"
            case .upNextSubjects: return "Subjects and strands"
            case .upNextNotALesson: return "Not a lesson"
            case .meetings: return "Meetings"
            case .notesForClaude: return "Notes for Claude"
            case .schoolDay: return "The school day"
            case .weeklyBlocks: return "The week"
            case .oneDayChanges: return "One day's times"
            case .classroomSharing: return "Classroom sharing"
            case .ageIndicators: return "Age indicators"
            case .quickCapture: return "Quick capture"
            case .attendanceEmail: return "Attendance to the School"
            case .jewishSchool: return "Jewish school"
            case .mergedClasses: return "Merged classes"
            case .appleCalendar: return "Apple Calendar events"
            case .tide: return "Tide"
            case .claudeDesktop: return "Claude Desktop"
            case .albums: return "Albums"
            case .siri: return "Siri and Shortcuts"
            case .iCloud: return "iCloud"
            case .backups: return "Backups"
            case .settingsTransfer: return "Move settings to another device"
            case .syncHistory: return "Sync details and history"
            case .backupSchedule: return "Backup schedule"
            case .maintenance: return "Repairs"
            case .cleanUp: return "Clean up leftovers"
            case .libraryCheck: return "Library check"
            }
        }

        var systemImage: String {
            switch self {
            case .schoolYearStart: return "calendar.badge.clock"
            case .daysOff: return "calendar"
            case .newYear: return "sparkles"
            case .upNext: return "arrow.triangle.2.circlepath"
            case .upNextMoreRules: return "list.bullet.rectangle"
            case .upNextExceptions: return "person.crop.circle.badge.exclamationmark"
            case .upNextSubjects: return "square.stack.3d.up"
            case .upNextNotALesson: return "note.text"
            case .meetings: return "person.2"
            case .notesForClaude: return "text.bubble"
            case .schoolDay: return "clock"
            case .weeklyBlocks: return "calendar.day.timeline.left"
            case .oneDayChanges: return "calendar.badge.exclamationmark"
            case .classroomSharing: return "person.2.fill"
            case .ageIndicators: return "paintpalette.fill"
            case .quickCapture: return "plus.circle.fill"
            case .attendanceEmail: return "checkmark.circle.fill"
            case .jewishSchool: return "star.of.david"
            case .mergedClasses: return "person.2.square.stack"
            case .appleCalendar: return "calendar.day.timeline.left"
            case .tide: return "water.waves"
            case .claudeDesktop: return "desktopcomputer"
            case .albums: return "books.vertical.fill"
            case .siri: return "mic.fill"
            case .iCloud: return "icloud.fill"
            case .backups: return "externaldrive.fill"
            case .settingsTransfer: return "arrow.left.arrow.right"
            case .syncHistory: return "clock.arrow.circlepath"
            case .backupSchedule: return "calendar.badge.clock"
            case .maintenance: return "wrench.and.screwdriver.fill"
            case .cleanUp: return "sparkles"
            case .libraryCheck: return "checklist"
            }
        }

        /// Other words a guide might search for to reach this card: the labels of its controls.
        var keywords: [String] {
            switch self {
            case .schoolYearStart:
                return ["School calendar", "Year start", "School year start", "Day counters"]
            case .daysOff:
                return ["School calendar", "Non-school days", "Holidays", "Clear this month"]
            case .newYear:
                return ["School calendar", "School year rollover", "Rollover", "Carried-over year plans",
                        "Grade guidelines", "Florida"]
            case .notesForClaude:
                return ["Claude", "Notes", "Running list", "Chat", "Delete a note"]
            case .schoolDay:
                return ["Lessons start", "Day start", "Clean-up", "Cleanup", "Lesson length", "A lesson lasts"]
            case .weeklyBlocks:
                return ["Lunch", "Recess", "Quiet time", "Specials", "Kodesh", "Blocks", "Add a block", "Block time",
                        "Free time", "Trip", "Every week"]
            case .oneDayChanges:
                return ["One day", "Change that day", "Science day", "Start late", "Early dismissal"]
            case .upNext:
                return ["Up next", "How it plans", "Basics", "Fill the day", "Lesson length", "A lesson takes",
                        "Largest group", "Groups of up to", "One lesson a morning", "Half day", "Album order",
                        "Three strands", "Subjects", "In order", "When ready"]
            case .upNextMoreRules:
                return ["Rules", "Who goes first", "Lessons she'll miss", "Strand untouched", "Built in",
                        "Keep a strand moving", "Variety", "Without a lesson", "Practice", "Prerequisites",
                        "Best size", "Big group", "Hold a lone child", "Wait for a group", "Half the group out",
                        "Wait for absent children", "Not ready", "Second lesson", "Two in a half day",
                        "A group with its own time", "Merged classes", "No strand waits", "Still need these",
                        "Back to standard", "Try it", "When should this start"]
            case .upNextExceptions:
                return ["Exceptions", "Special cases", "Isn't available", "Keep apart", "Keep together", "Keep with",
                        "Two in a half day", "Pause a subject", "Move up", "Move down", "Only in", "Not on",
                        "At most a week", "Ends on its own", "Type or say", "Turn back on"]
            case .upNextSubjects:
                return ["Strands", "Whole class for now", "Small groups"]
            case .upNextNotALesson:
                return ["Not a lesson", "Lessons", "Note for the guide", "Introduction"]
            case .meetings:
                return ["Meetings", "Meet with every child", "How often", "Meeting rhythm", "Every week",
                        "Every 2 weeks", "Every day", "Due for a meeting", "Overdue", "10 minutes"]
            case .classroomSharing:
                return ["Your assistant", "Assistant", "Members", "Set up classroom sharing",
                        "Manage sharing", "Stop sharing", "Leave classroom", "Invite", "Share",
                        YourName.title, "Name"]
            case .ageIndicators:
                return ["Lesson age", "Work age", "Warn after", "Overdue after",
                        "Colors", "Fresh color", "Warning color", "Overdue color", "School days", "Reset to defaults"]
            case .quickCapture:
                return ["Floating button", "Show the floating button", "Pie menu", "Quick actions"]
            case .attendanceEmail:
                return ["Email", "Send to", "From", "Name order", "Group by level", "Front desk", "Deadline",
                        "Remind me", "ParentLocker", "Send attendance by", "Sign in", "Sign out", "Match Names"]
            case .jewishSchool:
                return ["Add-ons", "Judaic", "Hebrew date", "Parsha", "This week", "Hebrew birthdays",
                        "Through a Jewish lens", "Chagim", "Holidays", "Torah portion"]
            case .mergedClasses:
                return ["Add-ons", "Merged", "Adolescents", "Other class", "Two classes", "Group time",
                        "Your times with them", "Add a time", "Lesson group size", "Joins sometimes"]
            case .appleCalendar:
                return ["Calendar", "Calendars", "Events", "Today"]
            case .tide:
                return ["To-dos", "Todos", "Share to-dos", "Connection address", "Classroom to-dos",
                        "New to-dos go to", "Show in the notebook"]
            case .claudeDesktop:
                return ["Claude", "MCP", "Anthropic", "Allow Claude Desktop access",
                        ClaudeDesktopFolders.title, ClaudeDesktopFolders.add, "Attach files", "Lesson files"]
            case .albums:
                return ["Albums folder", "Choose Albums Folder", "Add Albums Folder", "Remove folder", "PDF",
                        "Teaching albums", "Keep in iCloud", "Album search", "Read the Albums Again"]
            case .siri:
                return ["Siri", "Shortcuts", "Voice", "Attendance by voice", "Undo attendance",
                        "Log an observation", "Mark given", "Mark presented"]
            case .iCloud:
                return ["Sync", "Sync now", "iCloud sync", "Sync with iCloud", "Last synced", "Status"]
            case .backups:
                return ["Backup", "Back up now", "Last backup", "Back up automatically", "Automatic backups",
                        "Backup folder", "Show in Finder", "Reset to iCloud Drive", "Restore",
                        "Restore from a backup", "Merge", "Replace", "Add what's missing", "Replace my notebook"]
            case .syncHistory:
                return ["Sync details", "Sync history", "Changes waiting to send", "Errors", "Problems",
                        "Advanced", "Troubleshooting"]
            case .backupSchedule:
                return ["Back up every", "Also back up every", "Hours", "Keep", "Last backups",
                        "Include note photos", "Photos"]
            case .settingsTransfer:
                return ["Export settings", "Import settings", "Settings profile", "Settings file", "New device"]
            case .maintenance:
                return ["Reset local cache", "Re-download from iCloud", "Maintenance", "Repair",
                        "If sync gets stuck", "Out of date"]
            case .cleanUp:
                return ["Junk", "Leftovers", "Old records", "Orphaned records", "Duplicates", "Wasted space",
                        "Clean up"]
            case .libraryCheck:
                return ["Lessons", "Duplicate lessons", "Same name", "Untitled", "Album order", "No pages", "Strands",
                        "Check the library"]
            }
        }

        /// Whether the card sits on Sync and backup's Advanced and troubleshooting
        /// screen, which search opens before it scrolls.
        var isInSyncBackupAdvanced: Bool {
            switch self {
            case .syncHistory, .backupSchedule, .settingsTransfer, .maintenance, .cleanUp, .libraryCheck:
                return true
            default:
                return false
            }
        }

        /// Whether this build shows the card: Claude Desktop and Clean Up are Mac-only.
        var isAvailable: Bool {
            switch self {
            case .claudeDesktop, .cleanUp:
                #if os(macOS)
                return true
                #else
                return false
                #endif
            default:
                return true
            }
        }

        /// Case- and diacritic-insensitive match on the title or any keyword.
        func matches(_ query: String) -> Bool {
            let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return true }
            return ([title] + keywords).contains { $0.localizedStandardContains(query) }
        }
    }

    /// The Classroom pane's "Your name" card (`ClassroomYourNameCard`): the
    /// name the lead guide's assistants see. Search finds it through the
    /// Classroom sharing card's keywords.
    enum YourName {
        static let title = "Your name"
        static let systemImage = "person.text.rectangle"
        static let prompt = "First name"
        static let footer = "Your assistants see this name in attendance, in place of "
            + "\u{201C}your guide.\u{201D} Change it any time; their phones follow, old entries included."
        static let waiting = "Saved on this device. Your assistants will see it once iCloud is reachable."
        static let notSaved = "Not saved: the Apple Account on this device changed while saving. Type your name again."
    }

    /// The Claude Desktop card's list of folders Claude may attach lesson
    /// files from (`ClaudeDesktopSettingsView`, `MCPAttachFolders`). Mac only.
    enum ClaudeDesktopFolders {
        static let title = "Folders Claude can attach files from"
        static let footer = "Claude can attach a PDF or a picture from these folders to a lesson, "
            + "and from your album folders. It copies the file into the lesson, so it reaches "
            + "your iPad too. Nothing else in these folders is read."
        static let empty = "No folders yet."
        static let add = "Add Folder…"
        static let remove = "Remove"
        static let removeHelp = "Stop letting Claude attach files from this folder"
        static let notAdded = "Couldn’t add that folder. Choose it again."
    }

    /// The carried-over year plans sweep (`CarriedOverPlanSweepView`).
    enum CarriedOverSweep {
        static let saveFailedTitle = "Plans Not Changed"
        static let saveFailed = "Couldn’t save the changes to last year’s plans, so nothing was changed. Try again."
    }
}
