# Share links page

Uploaded to Cloudflare Pages as-is (no build step). It serves:

- `/.well-known/apple-app-site-association`: tells iPhones that `/i` links open PowerJack.
- `/i/`: shown when PowerJack isn't installed. It reads the name from the link to show it, and offers
  "Open in PowerJack" (the app's `powerjack://import` scheme) and "Get PowerJack".

The shared template or exercise is in the link after `#`. Browsers never send that part to the
server, so Cloudflare never sees or stores it.

The domain is set in `SharedLink.host` and `PowerJack.entitlements` (`applinks:<domain>`).
