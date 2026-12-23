# Security policy

## Supported versions

Fixes go into the latest release. data_x is in beta (0.x), so older versions get no separate patches.

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Report it privately instead: [open a security advisory](https://github.com/haccoo/data_x/security/advisories/new). Only the maintainers can see it.

Please include:

- the data_x version, platform and OS version,
- what an attacker could do, and what access they need for it,
- steps or code that show the problem.

Once a fix is released, the advisory is published and credits you, unless you prefer to stay anonymous.

## What counts

Examples: reading an encrypted database without its key, changing an encrypted file without data_x noticing, stored keys that other apps can read, or memory errors in the Rust engine caused by a crafted database file.

Someone who controls the running app or an unlocked, rooted device can read its data. That is outside what data_x can protect against.
