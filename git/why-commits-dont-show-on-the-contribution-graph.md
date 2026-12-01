# Why commits don't show on the contribution graph

_2026-12-01_

**Problem:** you pushed commits but the day on your GitHub profile stays gray.

**Fix:** check these, in order.

```bash
git config user.email     # must be an email on your GitHub account, or your noreply address
git log -1 --format='%ae' # the author email on your latest commit
```

1. The commit's author email has to be linked to your account. Your noreply address (`ID+username@users.noreply.github.com`) always counts.
2. The commit has to land on the repository's default branch (or `gh-pages`). Commits on other branches count once they're merged.
3. Commits in a fork don't count unless they're merged upstream.
4. Commits to private repositories only appear if private contributions are turned on: on your profile, open **Contribution settings** above the graph and select **Private contributions**. Others then see the activity without seeing which repository it was in.

**Why it works:** GitHub attributes contributions by the email on the commit, not by who pushed it. A wrong `user.email` on one machine silently drops all of that machine's work from your graph.
