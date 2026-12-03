# Proxy to DIYSEO for whatplatform.uk/blog, included by whatplatform.uk.conf after its rewrite
# (which drops the query string). diyseo.online is resolved when a request comes, not when nginx
# starts: proxy_pass uses $diyseo, set by the location before its rewrite, and the resolver of
# /etc/nginx/nginx.conf. A DNS failure breaks only the blog, never nginx's start or reload, and
# Cloudflare's address changes are followed.
limit_except GET { deny all; }
proxy_pass https://$diyseo$uri;
proxy_ssl_server_name on;
proxy_ssl_name diyseo.online;
proxy_ssl_verify on;
proxy_ssl_trusted_certificate /etc/ssl/certs/ca-certificates.crt;
proxy_ssl_verify_depth 3;
proxy_http_version 1.1;
proxy_connect_timeout 5s;
proxy_read_timeout 15s;

# Only these headers go upstream: nothing about the reader (no address, cookies, browser,
# language, referrer or client hints).
proxy_pass_request_headers off;
proxy_pass_request_body off;
proxy_set_header Host diyseo.online;
proxy_set_header X-Forwarded-Host whatplatform.uk;
proxy_set_header X-Forwarded-Proto https;
proxy_set_header User-Agent "whatplatform.uk blog proxy";
proxy_set_header Accept "text/html,application/xml;q=0.9,*/*;q=0.8";

# A redirect from DIYSEO points back to /blog here, never to diyseo.online or the site id.
proxy_redirect ~^(?:https://diyseo\.online)?/blog/cmx7jowoj0001nths4s1tq838/?(.*)$ https://whatplatform.uk/blog/$1;

proxy_hide_header Set-Cookie;
proxy_hide_header Strict-Transport-Security;
proxy_hide_header Content-Security-Policy;
proxy_hide_header X-Frame-Options;
proxy_hide_header X-Content-Type-Options;
proxy_hide_header Referrer-Policy;
proxy_hide_header Permissions-Policy;
proxy_hide_header X-XSS-Protection;
proxy_hide_header X-Powered-By;
proxy_hide_header NEL;
proxy_hide_header Report-To;
proxy_hide_header Link;
proxy_hide_header Vary;
# Cloudflare's, in front of diyseo.online: not ours (alt-svc would offer HTTP/3, which this nginx
# does not serve).
proxy_hide_header Alt-Svc;
proxy_hide_header CF-Ray;
proxy_hide_header CF-Cache-Status;
proxy_hide_header Server-Timing;

add_header Strict-Transport-Security "max-age=31536000; includeSubDomains" always;
add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options "DENY" always;
add_header Referrer-Policy "no-referrer" always;
add_header Content-Security-Policy "default-src 'none'; script-src 'none'; style-src 'self' https://diyseo.online; img-src 'self' https://diyseo.online; base-uri 'none'; form-action 'none'; frame-ancestors 'none'" always;
