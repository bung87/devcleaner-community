# UI/UX Improvements for MacDevCleaner

Based on current implementation analysis, here are practical improvements organized by priority.

## Current Implementation Overview

- **UI Framework**: NanoVG with GLFW
- **State Management**: AppState enum (asScan, asScanning, asClean)
- **Components**: App list with expandable items, info dialog, native toolbar
- **Animation System**: fadeOutAnim for list items, anim for dialogs
- **Hover Tracking**: Multiple hover indices (trash, arrow, info, etc.)

---

## High Priority

### 1. Empty State
**Current**: List appears empty when no cache found
**Improvement**: Show friendly empty state illustration

```
When all apps show "Nothing found":
┌─────────────────────────────────────┐
│  App          Status      Duration  │
├─────────────────────────────────────┤
│                                     │
│     🎉 No cache files found!        │
│                                     │
│     Your system is clean.           │
│                                     │
└─────────────────────────────────────┘
```

**Implementation**: Check if all apps have `task.cache.len == 0` after scan

---

### 2. Keyboard Navigation
**Current**: Mouse-only interaction
**Improvement**: Arrow keys + Enter/Delete

| Key | Action |
|-----|--------|
| ↑/↓ | Navigate between apps |
| Enter | Expand/collapse selected app |
| Delete | Clean selected app's cache |
| Escape | Close dialog / Cancel |
| Cmd+R | Rescan |

**Implementation**: Add `selectedAppIndex` to UI object, handle in `updateButtonState()`

---

### 3. Status Color Coding
**Current**: Plain text status
**Improvement**: Color-coded status indicators

| Status | Color | Background |
|--------|-------|------------|
| scanning... | Blue | Subtle blue tint |
| Nothing found | Green | Subtle green tint |
| 2.5 GB found | Orange | Subtle orange tint |
| cleaned | Gray | Faded |

**Implementation**: Use `ui.theme.accent`, `ui.theme.success`, etc.

---

## Medium Priority

### 4. Expand/Collapse Animation
**Current**: `expanded` boolean, instant toggle
**Improvement**: Smooth height animation

- Animate `expandedHeight` from 0 to calculated height
- Rotate chevron icon (▶ → ▼) smoothly
- Stagger child item appearance

**Implementation**: Add `expandAnim` field to AppEntry (0.0-1.0)

---

### 5. Better Info Icon Feedback
**Current**: Static "i" icon
**Improvement**: 
- Pulse animation on hover
- Different color when description available (blue) vs not (gray)
- Tooltip preview: "Click for details"

**Implementation**: Check `description.len > 0` in `generateFileTree()`

---

### 6. Trash Confirmation
**Current**: Immediate deletion
**Improvement**: 
- Undo toast (3 seconds): "Cleaned 2.5 GB • Undo"
- Or: Confirmation for large deletions (>1GB)
- Or: Double-click to delete

**Implementation**: Add `lastCleaned` buffer to UI, timer for undo window

---

## Low Priority

### 7. Scroll Indicators
**Current**: No visible scrollbar
**Improvement**: 
- macOS-style overlay scrollbar
- Fade in on scroll, fade out after delay
- Show scroll position

**Implementation**: Track scroll position, draw custom scrollbar in `drawAppList()`

---

### 8. Scan Progress Details
**Current**: Spinner only
**Improvement**:
- Per-app progress percentage
- Files scanned count
- Current directory being scanned
- Total progress bar at top

**Implementation**: Add progress callback to scanner, update Task object

---

### 9. Tooltips
**Current**: No hover tooltips
**Improvement**:
- Trash icon: "Move to trash"
- Info icon: "View project details"
- Chevron: "Expand/collapse"
- Path truncation: Full path on hover

**Implementation**: Add `tooltipText` and `tooltipTimer` to UI

---

## Technical Debt

### Code Organization
- [ ] Separate `ui.nim` into smaller modules:
  - `ui_dialogs.nim` - Info dialog, About dialog
  - `ui_list.nim` - App list rendering
  - `ui_input.nim` - Mouse/keyboard handling
  - `ui_theme.nim` - Theme application

### Performance
- [ ] Cache text measurements (partially done)
- [ ] Use dirty regions for redraws
- [ ] Lazy load project descriptions

### Accessibility
- [ ] VoiceOver labels for all interactive elements
- [ ] High contrast mode support
- [ ] Reduced motion support

---

## Implementation Order Recommendation

1. **Empty State** - Quick win, improves first-run experience
2. **Status Colors** - Visual polish, immediate feedback
3. **Keyboard Navigation** - Power user feature
4. **Trash Undo** - Safety improvement
5. **Expand Animation** - Polish
6. **Tooltips** - Discoverability
7. **Scroll Indicators** - Nice to have
8. **Progress Details** - Information density

---

## Notes

- Keep macOS Human Interface Guidelines in mind
- Maintain 60fps animations
- Test on both Retina and non-Retina displays
- Consider dark/light mode for all new UI elements