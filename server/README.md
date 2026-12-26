# Online sessions

Run one instance of presence.py with Python 3.10+ and local tls.crt and tls.key. Bind the restricted service only to loopback. Use an independent TLS passthrough route. Never package deployment credentials. Both clients pin the leaf certificate digest. Plan a client update ahead of certificate renewal.

POST /v1/online accepts a random 32-character lowercase hex session and a numeric three-component version. GET /v1/online returns only total and versions. Active entries expire after 90 seconds and are discarded on restart. Counts are voluntary, unauthenticated estimates and cannot measure unique people or prevent fabricated traffic.

Run python3 -B -m unittest in this directory.
