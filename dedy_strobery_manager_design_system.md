---
name: "Dedy Strobery Manager"
description: "Warm, approachable, high-legibility agricultural operations design system for Dedy Strobery Manager, built for non-technical farm and distribution managers on Android and desktop."
---

## Overview

Dedy Strobery Manager is a lightweight, family-run strawberry farm and distribution operations system in Rancabali, Ciwidey, Bandung. The interface is designed specifically for **Bu Tuti** (Operations and Finance Manager), who is comfortable with WhatsApp on Android and laptop but has never used a formal business management app before.

The visual direction is **warm, clean, and tactile agricultural modern**:
- **Approachable warmth:** A soft Warm Cream (`#FFF9F0`) canvas paired with crisp White (`#FFFFFF`) cards creates a calm, paper-ledger familiarity without feeling sterile or corporate.
- **High-clarity hierarchy:** Large headings, comfortable body copy, generous touch targets, and clear form labels minimize cognitive load and prevent input errors.
- **Restraint:** No glassmorphism, no excessive gradients, no decorative animations, and no dense ERP clutter. Every screen focuses on one clear operational task.

## Colors

The palette preserves the exact brand and operational colors specified for Dedy Strobery:
- **Strawberry Red (`#D9253F`):** Primary action buttons, active brand accents, and key highlights.
- **Leaf Green (`#2E7D4F`):** Positive stock indicators, harvest additions, and success states.
- **Warm Cream (`#FFF9F0`):** Main page background across all screens.
- **White (`#FFFFFF`):** Elevated cards, tables, modals, and form surfaces.
- **Dark Charcoal (`#292929`):** Primary headings, body text, and numeric figures.
- **Muted Gray (`#737373`):** Supporting labels, secondary metadata, and inactive navigation items.
- **Light Border (`#E8E1D8`):** Subtle card outlines, table dividers, and input borders.

```yaml
colors:
  strawberry-red: "#D9253F"
  leaf-green: "#2E7D4F"
  warm-cream: "#FFF9F0"
  surface-white: "#FFFFFF"
  dark-charcoal: "#292929"
  muted-gray: "#737373"
  light-border: "#E8E1D8"
  primary: "#D9253F"
  on-primary: "#FFFFFF"
  primary-hover: "#BE062F"
  primary-container: "#FFEDEC"
  on-primary-container: "#680014"
  secondary: "#2E7D4F"
  on-secondary: "#FFFFFF"
  secondary-container: "#C2FFD2"
  on-secondary-container: "#00391D"
  surface: "#FFF9F0"
  on-surface: "#292929"
  surface-card: "#FFFFFF"
  on-surface-card: "#292929"
  surface-subtle: "#F6F0E7"
  on-surface-subtle: "#494640"
  on-surface-muted: "#615E57"
  outline: "#E8E1D8"
  outline-strong: "#CBC6BD"
  warning: "#904D00"
  on-warning: "#FFFFFF"
  warning-container: "#FFEDE3"
  on-warning-container: "#4D2600"
  error: "#BA1A1A"
  on-error: "#FFFFFF"
  error-container: "#FFEDEA"
  on-error-container: "#690005"
```

## Typography

**Inter** is used across all roles for its open counters, tall x-height, and crisp `tabular-nums` rendering on Indonesian Rupiah (`Rp`) figures and kilogram weights. Sizes are intentionally generous so Bu Tuti can read labels, numbers, and buttons effortlessly on both a 390px Android screen and a 1440px laptop.

```yaml
typography:
  display-lg:
    fontFamily: "Inter"
    fontSize: 36px
    fontWeight: 700
    lineHeight: 44px
    letterSpacing: -0.5px
  display-lg-mobile:
    fontFamily: "Inter"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 36px
    letterSpacing: -0.25px
  headline-lg:
    fontFamily: "Inter"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 36px
    letterSpacing: -0.25px
  headline-md:
    fontFamily: "Inter"
    fontSize: 22px
    fontWeight: 700
    lineHeight: 30px
    letterSpacing: -0.2px
  headline-sm:
    fontFamily: "Inter"
    fontSize: 18px
    fontWeight: 600
    lineHeight: 26px
    letterSpacing: -0.1px
  body-lg:
    fontFamily: "Inter"
    fontSize: 16px
    fontWeight: 400
    lineHeight: 24px
    letterSpacing: 0px
  body-md:
    fontFamily: "Inter"
    fontSize: 15px
    fontWeight: 400
    lineHeight: 22px
    letterSpacing: 0px
  body-sm:
    fontFamily: "Inter"
    fontSize: 14px
    fontWeight: 400
    lineHeight: 20px
    letterSpacing: 0px
  label-lg:
    fontFamily: "Inter"
    fontSize: 15px
    fontWeight: 600
    lineHeight: 20px
    letterSpacing: 0px
  label-md:
    fontFamily: "Inter"
    fontSize: 13px
    fontWeight: 600
    lineHeight: 18px
    letterSpacing: 0.1px
  label-sm:
    fontFamily: "Inter"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 16px
    letterSpacing: 0.2px
```

## Layout & Spacing

The application uses a **Desktop-First Responsive Grid** targeting **1440px** on desktop and adapting cleanly to **390px** on mobile Android devices with zero horizontal overflow.

- **Desktop (≥ 1024px):** Persistent left sidebar (`260px` wide) with brand identity and navigation, paired with a scrollable main content area (`32px` page padding, `24px` grid gaps, max content width `1120px`).
- **Mobile (< 1024px):** Compact top header with menu toggle (slide-over drawer) and user badge, full-width single-column cards, stacked form fields, and full-width primary action buttons (`min-height: 48px`) for comfortable thumb tapping.

```yaml
spacing:
  gutter-xs: 4px
  gutter-sm: 8px
  gutter-md: 16px
  gutter-lg: 24px
  gutter-xl: 32px
  section: 40px
  page-margin: 24px
```

## Elevation & Depth

Hierarchy relies on **clean surface contrast and subtle ambient shadows** rather than heavy drop shadows or translucent blurs:
- **Base canvas:** Warm Cream (`#FFF9F0`) sits at the lowest visual plane.
- **Cards, tables, and form containers:** White (`#FFFFFF`) with a `1px` Light Border (`#E8E1D8`) and a soft, diffused shadow (`0 2px 8px rgba(41, 41, 41, 0.05)`).
- **Modals and dropdown menus:** White (`#FFFFFF`) with a slightly stronger shadow (`0 12px 32px rgba(41, 41, 41, 0.12)`) and a solid dark scrim (`rgba(41, 41, 41, 0.45)`)—no backdrop blur or glassmorphism.

## Shapes

Generous, friendly corner radii soften the interface while keeping forms and tables structured and legible.

```yaml
rounded:
  sm: 6px
  DEFAULT: 10px
  md: 12px
  lg: 16px
  xl: 20px
  full: 9999px
```

## Motion & Micro-interaction

Motion is brisk, functional, and understated. Interactive controls respond immediately on hover and press, and modals enter smoothly without decorative bouncing or looping animations.

```yaml
motion:
  state-change:
    duration: 120ms
    delay: 0ms
    timingFunction: ease-out
  surface-enter:
    duration: 200ms
    delay: 0ms
    timingFunction: cubic-bezier(0.2, 0, 0, 1)
  surface-exit:
    duration: 150ms
    delay: 0ms
    timingFunction: cubic-bezier(0.3, 0, 1, 1)
```

## Voice & Content Strategy

- **Language & Tone:** Natural, warm, and straightforward Indonesian (`Bahasa Indonesia`) suited to a family-run agricultural business. Avoid technical jargon or overly formal corporate phrasing.
- **Capitalisation:** Sentence case for supporting text, status messages, and alerts; Title Case for screen titles, navigation items, and button labels (`Catat Panen`, `Simpan Petani`, `Masuk`).
- **Action Labels:** Clear verb-noun phrases (`Catat Panen`, `Tambah Petani`, `Simpan Panen`, `Simpan Petani`) instead of generic `OK` or `Submit`.
- **Numbers & Currency:** Use Indonesian number formatting with `tabular-nums`: `Rp35.000`, `Rp980.000`, `45 kg`, `12 orang`.

## Components

Component implementations live as individual HTML sticker sheet files in
`components/`. Each file contains the canonical, styled HTML components with
`<!-- COMPONENT: name -->` comment markers. Read each file before use.

- **Alert** → `@components/alert.html` — `alert-info`
- **Button** → `@components/button.html` — `button-primary`, `button-icon`, `button-with-icon`
- **Card** → `@components/card.html` — `card-elevated`, `card-action`, `card-interactive`, `card-interactive-2`
- **Input Field** → `@components/input-field.html` — `input-field-text`, `input-field-icon`
- **Modal** → `@components/modal.html` — `modal-standard`, `modal-alert`, `modal-drawer`
- **Table** → `@components/table.html` — `table-standard`, `table-interactive`, `table-selectable`
