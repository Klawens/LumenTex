# Online sessions

Run one instance of presence.py with Python 3.10+ and local tls.crt and tls.key. Bind the restricted service only to loopback. Use an independent TLS passthrough route. Never package deployment credentials. Both clients pin the leaf certificate digest. Plan a client update ahead of certificate renewal.

POST /v1/online accepts a random 32-character lowercase hex session and a numeric three-component version. Starting with version 3.0.2 on both platforms, it also sends platform (`mac` or `windows`). GET and POST return total, versions and platforms. The platforms object includes mac, windows and unknown. Windows-only 3.0.1 is counted as Windows even without a platform field. Older clients count toward unknown. Active entries expire after 90 seconds and are discarded on restart. Counts are voluntary, unauthenticated estimates and cannot measure unique people or prevent fabricated traffic.

Run python3 -B -m unittest in this directory.

## Feature requests and bug reports

The service also needs feature_board.py next to presence.py and a private writable directory at ~/.local/share/lumentex-board (mode 0700). Keep the program and TLS directory read-only. The unit uses live mode. Running presence.py with no argument serves counts only. The preview mode uses a separate preview.sqlite3 and /v1/requests-preview prefix. Live mode uses live.sqlite3 and /v1/requests. Only one mode is served at a time.

Each POST to /v1/requests contains a single plain-text message (1–300 Unicode code points after normalization) and a random per-submission nonce for retries. Version 3.0.2 on both platforms also sends platform (`mac` or `windows`) and kind (`feature` or `bug`). Both fields appear in open and history lists. The selected platform can differ from the device used to submit. Deploy the server before updating clients. Back up the database first. On startup, older rows gain defaults of `unknown` and `feature`, also used for submissions from 3.0.0 and Windows 3.0.1. No editing, retraction or completion endpoint is exposed. GET /v1/requests/open/0 and GET /v1/requests/history/0 return up to 30 newest IDs, their messages and the release tag if completed. For the next page use the last ID in place of 0. Messages are public and persistent. Never include secrets, manuscript content or personal data. No login is required. The shared limits are 20 new messages per minute and 500 per day. This limits volume but cannot stop all spam.

## Mark requests completed

In the public GitHub release notes for Klawens/LumenTex, put the completed request IDs on a dedicated line. For example, to close only requests 12 and 15, use the following line without backticks.

    LumenTex-Completed: #12, #15

Do not include example markers in a release. The service checks the public GitHub Releases API at startup and every ten minutes. No board data is sent to GitHub. It skips drafts, prereleases, non-vX.Y.Z tags and releases predating a request. Ordinary mentions of issue numbers have no effect. The first matched release is retained if notes are edited later. A failed fetch leaves the board available and retries next cycle. Refresh or reopen the board to see updated statuses.
