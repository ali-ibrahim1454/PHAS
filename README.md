# PHAS — Personal Health Analytics & Monitoring System
### Final Year Project · Phase 1 (50%) · iOS App

---

## 📌 Project Overview

PHAS is a privacy-first iOS health analytics app that uses **iPhone's built-in sensors** to monitor and analyse a user's health patterns — without any wearable device. All data is processed and stored **locally on the device** using Apple's CoreData framework. No cloud, no third-party servers.

**Target Users:** Students, office workers, elderly users, and anyone who wants simple health tracking directly from their iPhone.

---

## 🎯 FYP Completion Status

| Phase | Status | Coverage |
|-------|--------|----------|
| **Phase 1 (Current)** | ✅ Complete | 50% |
| Phase 2 (Planned) | 🔄 In Development | 50% |

---

## ✅ Phase 1 — Completed Modules

### 1. Authentication System (Full)
- **Splash Screen** — animated logo with loading indicator
- **Onboarding** — 3 interactive slides explaining app features
- **Login** — email/password validation with error handling
- **Sign Up** — real-time password strength indicator, terms agreement
- **Forgot Password** — email reset flow with confirmation screen
- **Reset Password** — password strength meter, match validation, success animation
- **Permissions Screen** — real HealthKit + CoreMotion + Notifications authorization

### 2. Home Dashboard
- **Live Health Score Ring** — computed from real HealthKit data (steps, sleep, HR, gait)
- **4 Stat Cards** — Steps, Calories, Sleep Quality, Energy Level (all live)
- **Weekly Steps Chart** — powered by CoreData stored sessions
- **Dynamic Insight** — auto-generated tip based on current health state

### 3. Activity Tracking (Live CoreMotion)
- **Live Accelerometer Wave** — real 30Hz X/Y/Z data visualised
- **Step Count** — live from CMPedometer
- **Active Minutes & Calories** — from HealthKit
- **Cadence** — steps per minute (live)
- **Distance** — from CMPedometer
- **Sedentary Time** — computed from motion activity
- **Floors Climbed** — from CMPedometer
- **VO₂ Max** — from HealthKit with fitness category label
- **Inactivity Alert** — shown when user is stationary

### 4. Health Tips
- **14 evidence-based health tips** across 4 categories
- **Search** — filter tips by keyword
- **Category filter** — All / Activity / Sleep / Nutrition / Mental
- **Bookmark tips** — save favourites within session
- **Expandable cards** — read full tip + science reference
- No sensors required — educational module

### 5. Profile & Health Vitals
- **Editable profile** — name, age, height, weight (persisted via AppStorage)
- **Live BMI calculator** — updates as you change height/weight
- **BMI gauge** — visual indicator with category (Underweight/Normal/Overweight/Obese)
- **HealthKit connection status** — shows authorized/unauthorized state
- **App info** — version, framework list, FYP phase
- **Sign Out** — clears session and returns to onboarding

---

## ✅ Phase 2 — Implemented in this build
| Module | Status |
|--------|--------|
| **Gait & Balance Diagnostics** | ✅ live 50 Hz accel+gyro, SRDS scoring, balance test, alerts |
| **Smart Sleep Environment Monitor** | ✅ schedule, mic metering, motion disturbances, scoring, nightly storage |
| **Health Pattern Detection** | ✅ rolling 14-day rule engine with extensible rules |
| PDF report (1 day / 7 days / 3 months) | ✅ |
| Analytics charts, Settings, Alerts screen | 🔄 still to do |

---

## 🏗️ Project Architecture

```
PHAS/
├── PHASApp.swift                    App entry point
├── DesignSystem.swift               Colors, fonts, shared UI components
├── RootOnboardingViews.swift        Splash, Root navigator, Onboarding
├── AuthViews.swift                  Login, SignUp, ForgotPassword, ResetPassword
├── PermissionsView.swift            Real HealthKit + CoreMotion auth
│
├── Managers/
│   ├── HealthKitManager.swift       All HealthKit queries + live observers
│   ├── MotionManager.swift          CoreMotion: accelerometer, pedometer, activity
│   └── EnvironmentMonitor.swift     AVFoundation mic → noise level (Phase 2)
│
├── Data/
│   ├── CoreDataStack.swift          PersistenceController + HealthRepository
│   ├── CoreDataModels.swift         NSManagedObject subclasses
│   └── PHASMODEL.xcdatamodeld       CoreData schema (3 entities)
│
└── Screens/
    ├── HomeDashboardView.swift      Main tab + Home dashboard
    ├── ActivityView.swift           Live activity tracking
    ├── HealthTipsView.swift         Educational health tips
    └── ProfileView.swift            User profile + live vitals
```

---

## 🛠️ Technologies Used

| Framework | Purpose |
|-----------|---------|
| **SwiftUI** | Entire UI — declarative, native iOS |
| **HealthKit** | Steps, calories, sleep schedule, walking metrics |
| **CoreMotion** | Live accelerometer, pedometer, activity classification |
| **CoreData** | Local session storage — encrypted on-device |
| **AVFoundation** | Ambient noise monitoring (Phase 2) |
| **PDFKit** | Health report export (Phase 2) |
| **UserNotifications** | Smart health alerts (Phase 2) |

---

## 📊 Real Data Sources

| Data Point | Source | Update Rate |
|-----------|--------|-------------|
| Step count | CMPedometer | Live from midnight |
| Distance walked | CMPedometer | Live |
| Floors climbed | CMPedometer | Live |
| Cadence (steps/min) | CMPedometer | Live |
| Active minutes | HealthKit | Session-based |
| Active calories | HealthKit | Session-based |
| VO₂ Max | HealthKit | Latest sample |
| Sleep duration | HealthKit | Last night |
| Walking speed | HealthKit | Latest sample |
| Walking asymmetry | HealthKit | Latest sample |
| Accelerometer X/Y/Z | CoreMotion | 30 Hz live |
| Gait symmetry score | CoreMotion | Computed from step intervals |
| Activity type (walk/run/etc.) | CMMotionActivityManager | Live |
| Health sessions history | CoreData | Saved every 5 min |

---

## ⚙️ Setup Instructions

### Requirements
| | Minimum | Recommended |
|-|---------|-------------|
| Xcode | 15.0 | 16.0+ |
| iOS | 16.0 | 17.0+ |
| Swift | 5.9 | 5.10 |
| Device | Real iPhone | iPhone 15 Pro |

> **Note:** HealthKit and CoreMotion require a real iPhone. The simulator uses fallback values.

---

### Step 1 — Open Project
Unzip the project folder and double-click **`PHAS.xcodeproj`** to open in Xcode.

---

### Step 2 — Set Signing Team
1. In Xcode, click the **PHAS** project in the Navigator (top left)
2. Select the **PHAS** target
3. Go to **Signing & Capabilities** tab
4. Under **Signing**, set **Team** to your Apple ID

---

### Step 3 — Verify HealthKit Capability
In **Signing & Capabilities**, confirm **HealthKit** is listed. If not:
- Click **+ Capability**
- Search for **HealthKit** and double-click to add

---

### Step 4 — Connect iPhone & Run
1. Connect your iPhone via USB cable
2. Trust the computer if prompted on your iPhone
3. Select your iPhone in the Xcode toolbar (top centre)
4. Press **⌘R** to build and run

---

### Step 5 — Grant Permissions (First Launch)
On first launch, tap **Allow** on:
- HealthKit — all health categories
- Motion & Fitness
- Notifications (optional)

---

## 🔐 Authentication Flow

```
App Launch
    │
    ▼
Splash Screen (2.8s animated)
    │
    ▼
Onboarding (3 slides — first launch only)
    │
    ▼
Login Screen ──────────► Sign Up Screen
    │                         │
    │◄────────────────────────┘
    │
    ├──► Forgot Password ──► Reset Password ──► Success ──► Login
    │
    ▼
Permissions Screen (real HealthKit + CoreMotion auth)
    │
    ▼
Home Dashboard (live data begins)
```

**Test Login:**
- Email: any valid email (e.g. `test@test.com`)
- Password: any 6+ characters

---

## 🎨 Design System

### Colour Palette
| Name | Hex | Usage |
|------|-----|-------|
| Navy | `#080c18` | Screen backgrounds |
| Navy Deep | `#0a0e1a` | Auth backgrounds |
| Blue | `#0070e0` | Primary actions, rings |
| Teal | `#00c6a2` | Gradients, accents |
| Green | `#00c88a` | Success, health good |
| Purple | `#6c80ff` | Sleep, analytics |
| Amber | `#f5a623` | Warnings |
| Red | `#ff5252` | Errors, danger |

### Typography
- **Display:** SF Rounded, Bold, 22–48px
- **Body:** SF Pro, Regular, 13–14px
- **Caption:** SF Pro, Medium, 9–11px, uppercase tracking

### Key Components (DesignSystem.swift)
| Component | Purpose |
|-----------|---------|
| `PHCard` | Frosted glass card container |
| `PHPrimaryButton` | Blue-to-teal gradient button with loading state |
| `PHTextField` | Input field with icon + secure toggle |
| `PHLogoView` | Animated PHAS ring logo |
| `PHTabBar` | Custom 5-tab bottom navigation |
| `AccelerometerWaveView` | Real-time wave from buffer array |
| `InsightBanner` | Coloured tip/alert card |
| `ScoreProgressCard` | Score with animated progress bar |

---

## 💾 CoreData Schema

### Entity: `HealthSession`
Stores one record per auto-save (every 5 minutes while app is open).

| Attribute | Type | Description |
|-----------|------|-------------|
| id | UUID | Unique identifier |
| date | Date | Session timestamp |
| steps | Integer 64 | Step count |
| activeMinutes | Integer 64 | Exercise minutes |
| caloriesBurned | Double | Active calories |
| sleepQuality | Double | 0–100% quality score |
| sleepDuration | Double | Hours last night |
| healthScore | Double | Computed 0–100 |
| walkingSymmetry | Double | Gait symmetry % |
| stabilityScore | Double | Balance score 0–100 |
| noiseLevel | Double | Ambient noise dB |
| energyLevel | String | Low / Medium / High |
| fallRisk | String | Low / Moderate / High |

---

## 🔒 Privacy Architecture

- **All data stored on-device only** using CoreData with iOS file protection
- **No network requests** — zero cloud dependency
- **No third-party SDKs** — 100% Apple frameworks
- **HealthKit read-only** — app never writes to Apple Health
- **Microphone** — used only during sleep monitoring (Phase 2), never recorded or stored as audio
- User can sign out to clear session; data remains for privacy

---

## 📋 Viva Demo Flow

For a smooth 10-minute demonstration:

1. **Splash** → auto-transitions in 2.8 seconds
2. **Onboarding** → swipe through 3 slides, tap Get Started
3. **Sign Up** → type a name, email, password — show strength meter
4. **Login** → sign in → show validation
5. **Permissions** → tap Allow & Continue → grant HealthKit
7. **Activity tab** → show live accelerometer wave moving in real time, step count, VO₂ Max
8. **Health Tips tab** → search "sleep", switch categories, bookmark a tip
9. **Profile tab** → show live vitals from HealthKit, adjust height/weight → BMI updates
10. **Phase 2 tab** → show planned features listed

---

## 👤 Developer

| | |
|-|-|
| **Name** | Ahmad |
| **Project** | Personal Health Analytics & Monitoring System |
| **Course** | Final Year Project — 7th Semester |
| **Phase** | Phase 1 of 2 (50% complete) |
| **Platform** | iOS — Native SwiftUI |

---

*PHAS — Your Health Insights, Powered by iPhone*
*No wearable. No cloud. Just your iPhone.*
