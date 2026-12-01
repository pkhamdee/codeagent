---
title: A short name for the product
repo: your-github-user/product-name
---

Say what you want in your own words. A paragraph is enough. The factory decides
whatever you leave open and marks each of those calls in the brief and the release
note, so write down the things you care about:

- Who it is for and why they want it.
- What it must do in the first release. What can wait.
- What would make it a failure even if it works.
- Any stack, platform, or library you want used.
- Things you have seen elsewhere and liked or hated.

`repo:` is the GitHub repository the factory works in. Leave it out for
`<your gh user>/<slug>`. If it does not exist, the factory creates it as a private
repo. If it exists, the factory clones it and treats the idea as a change to it.
Every ticket becomes an issue there, every change a pull request, and the release a
`release/N.x` branch, a `vX.Y.Z` tag, a GitHub Release, and the app running at
http://<slug>.localhost on the local cluster, after you approve production.

Start it with `/factory ideas/inbox/<file>.md` in Claude Code, or just `/factory "<your idea>"`.
