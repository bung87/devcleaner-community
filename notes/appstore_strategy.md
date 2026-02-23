# Mac Dev Cleaner - App Store Strategy Notes

## App Store Viability: ✅ Good Candidate

### Strengths
- **Clear value proposition** - Disk cleaning is a proven, in-demand utility category
- **Developer-focused niche** - Targets a specific audience with real pain points (cache bloat)
- **Multi-language support** - Covers Rust, Zig, Swift, Gradle, Maven, Node.js, Python, Flutter, etc.
- **Safe operations** - Only cleans build artifacts, not user data
- **Modern native UI** - Built with Nim for performance

### Considerations Before Submitting

1. **Sandboxing restrictions** - macOS App Store requires strict sandboxing. Your app needs full disk access, which requires:
   - Entitlements for `com.apple.security.files.user-selected.read-write`
   - Users must grant Full Disk Access in System Preferences
   - Clear explanation in your app description

2. **App Review Guidelines** - Utility apps are allowed, but:
   - Must not duplicate built-in macOS functionality
   - Must provide clear value beyond free alternatives
   - UI must be polished and follow macOS design guidelines

3. **Competition** - You'll compete with:
   - **Free**: [CleanMyMac X](https://macpaw.com/cleanmymac) (paid but popular), [OnyX](https://www.titanium-software.fr/en/onyx.html) (free)
   - **Paid**: [DaisyDisk](https://daisydiskapp.com/), [GrandPerspective](http://grandperspectiv.sourceforge.net/)

   **What Competitors Do:**
   - **CleanMyMac X** - All-in-one system optimizer (large, expensive, feature bloat)
   - **OnyX** - Runs system maintenance in background with no details about what will be cleaned
   - **DaisyDisk** - Visual disk space analyzer, manual cleanup only
   - **GrandPerspective** - Open-source treemap visualization tool

   **Key Differences with MacDevCleaner:**
   - **Developer-focused** - Competitors target general users; we specialize in developer cache files
   - **Multi-language support** - Covers Rust, Zig, Swift, Gradle, Maven, Node.js, Python, Flutter, etc.
   - **Lightweight** - No bloatware, just clean cache files
   - **Safe** - Only cleans build artifacts, never touches user data
   - **Modern native UI** - Built with Nim for smooth performance

---

## Pricing Recommendations

| Model | Price | Pros | Cons |
|-------|-------|------|------|
| **Paid Upfront** | **$4.99 - $9.99** | Simple, immediate revenue | Higher barrier to entry |
| **Freemium** | Free + $4.99 IAP | Lower barrier, try-before-buy | More complex to implement |
| **Subscription** | $1.99/mo or $9.99/yr | Recurring revenue | Hard sell for a utility |

### My Recommendation: **$4.99 - $6.99 One-Time Purchase**

**Rationale:**
- Developer tools audience is willing to pay for quality utilities
- Price is low enough to be an impulse buy
- High enough to signal quality vs free alternatives
- One-time purchase fits the "do one thing well" utility model

### Positioning Tips
- Emphasize **time saved** (manual cache cleanup is tedious)
- Highlight **safety** (only cleans build artifacts)
- Show **disk space recovered** statistics
- Target keywords: "developer tools", "disk cleaner", "cache cleaner", "free up space"
