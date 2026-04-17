# Reddit Posting Strategy

## Primary Targets

### r/macapps (Best for direct promotion)
**Rules:** Self-promo allowed if disclosed, use [OC] tag, be helpful

**Title:** [OC] DevCleaner — I built a tool to clean 40GB of dev cache from my 256GB MacBook

**Post:**
```
I kept running out of disk space and couldn't figure out why. Investigation revealed:

- 25GB of node_modules from old npm/yarn/pnpm projects
- 10GB of package manager caches
- 47GB of Xcode DerivedData
- Plus Docker, Rust, Python caches...

**95GB of dev artifacts on a 256GB SSD.**

I built DevCleaner to automate finding and cleaning these safely:

- Scans 40+ dev tools automatically
- Shows everything before deleting
- Moves to Trash first (not permanent delete)
- Native macOS app (built with Nim + GLFW)

**Useful commands to check your own disk:**
```bash
# Find all node_modules
find ~ -name "node_modules" -type d -exec du -sh {} \; 2>/dev/null | sort -hr | head -20

# Check Xcode cache
du -sh ~/Library/Developer/Xcode/DerivedData
```

I wrote about my experience here: https://dev.to/bradley_nash/how-npm-pnpm-and-yarn-ate-40gb-of-my-256gb-ssd-7lb

If you're struggling with the same problem, I'm offering it for $4.99 on Gumroad while I gather feedback: https://bradleynash.gumroad.com/l/devcleaner

Happy to answer questions!
```

---

### r/webdev (Focus on the JavaScript problem)
**Rules:** Strict no self-promo. Frame as a discussion, soft pitch in comments.

**Title:** How much disk space do your node_modules folders take up?

**Post:**
```
Just checked my 256GB MacBook and found 25GB of node_modules from old projects.
Some from 2022. I haven't touched those projects in years, but the dependencies 
just... sat there.

npm, pnpm, and yarn caches added another 10GB. Combined with Xcode caches, 
I was at 90GB of dev artifacts. On a 256GB drive.

Ran this to find them all:
```bash
find ~ -name "node_modules" -type d -exec du -sh {} \; 2>/dev/null | sort -hr | head -20
```

What's your biggest disk space offender? Anyone else hit this wall?
```

**Follow-up comment (after some replies):**
```
I ended up building a small tool to automate finding and cleaning these — 
safely moves to Trash first so you can verify. Demo: https://go.screenpal.com/player/cOejbvnZZpH?ff=1&ahc=1&dcc=1&tl=1&bg=transparent&share=1&download=1&embed=1&cl=1&width=100%25&height=100%25

Tool: https://bradleynash.gumroad.com/l/devcleaner ($4.99, disclosure: I made this)
```

---

### r/programming (Broad reach, strict rules)
**Rules:** No direct promotion. Must spark genuine discussion.

**Title:** Dev tools quietly eating your disk: how do you manage cache bloat?

**Post:**
```
TIL my development workflow has a hidden cost: disk space.

I found:
- 25GB of node_modules across abandoned projects
- 10GB of npm/pnpm/yarn caches
- 47GB of Xcode DerivedData
- 8GB of Docker images I forgot about

95GB total. On a 256GB SSD.

The kicker: I can't just `rm -rf` these blindly. Some node_modules might 
be from active projects. Xcode caches might be actively used builds.

How do you manage this? Manual cleanup scripts? Just buy a bigger SSD?
Let it ride until your OS complains?

Curious how other devs handle cache hygiene.
```

**Follow-up (after discussion):**
```
Update: I ended up building something to handle this — scans and previews 
everything before moving to Trash. Demo video: https://go.screenpal.com/player/cOejbvnZZpH?ff=1&ahc=1&dcc=1&tl=1&bg=transparent&share=1&download=1&embed=1&cl=1&width=100%25&height=100%25
```

---

### r/javascript (Target the npm/pnpm/yarn crowd)
**Rules:** Tech-focused, promotional content removed quickly. Be subtle.

**Title:** The hidden cost of npm install: node_modules never die

**Post:**
```
Found 25GB of node_modules on my machine from projects I abandoned years ago.

The pattern:
1. git clone some tutorial/project
2. npm install
3. Mess with it for a day
4. Forget about it forever
5. node_modules lives forever

Multiply by npm, pnpm, and yarn (I use all three for different projects) 
and you get a serious disk space problem.

npm cache was 3GB. pnpm store was 5GB. yarn cache was 2GB.

Anyone else audited their dependency graveyard recently?
```

---

### r/SideProject (For the indie builder angle)
**Rules:** Self-promo allowed, encourage discussion

**Title:** Built a cache cleaner after node_modules ate 40GB of my SSD

**Post:**
```
My MacBook kept running out of space. Investigation revealed:
- 25GB node_modules (old projects)
- 10GB npm/pnpm/yarn caches
- Plus Xcode, Docker, Rust builds...

95GB of dev cache on a 256GB machine.

Built DevCleaner to find and clean these safely. One-click scan, 
preview before delete, moves to Trash (not permanent).

Supports 40+ dev tools.

Demo: https://go.screenpal.com/player/cOejbvnZZpH?ff=1&ahc=1&dcc=1&tl=1&bg=transparent&share=1&download=1&embed=1&cl=1&width=100%25&height=100%25

Post about it: https://dev.to/bradley_nash/how-npm-pnpm-and-yarn-ate-40gb-of-my-256gb-ssd-7lb

Pricing: $4.99 while gathering feedback: https://bradleynash.gumroad.com/l/devcleaner

Questions or feedback welcome!
```

---

## Posting Order

1. **r/webdev** first — biggest community, spark genuine discussion
2. **Wait 1-2 days**, then comment with your tool link if there's engagement
3. **r/macapps** — direct promotion allowed, good conversion
4. **r/SideProject** — indie hacker community, supportive
5. **r/javascript** — if you want more JS-specific discussion

## Reddit Tips

- **Timing matters:** Weekday mornings US time (9-11am EST) gets most eyeballs
- **Engage with every comment:** Even just "Thanks!" — Reddit algorithm loves it
- **Don't delete posts:** Even if they flop, leave them up
- **Karma check:** Some subs require minimum karma — if you get auto-removed, build karma in other subs first
- **One sub at a time:** Don't spam the same post across 5 subs simultaneously

---

## If You Get Removed/Reported

Don't argue with mods. Message them politely:
```
Hi, sorry if I violated a rule. I'm new to self-promotion here. 
Can you tell me what I should change to make this post acceptable?
```

Most mods will help you fix it.
