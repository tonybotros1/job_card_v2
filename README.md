# Job Card

Job cards for a car workshop: every vehicle that comes in gets a card with its details, photos,
the customer's signature and its progress through the workshop.

## What it does

- **Android app** for the workshop floor: add a card, take photos and a video, capture the
  customer's signature, move the car through its stages, search by plate or chassis number.
- **Web portal** for the office: dashboard, new and finished cards, full-size photo viewer,
  staff accounts.
- **Vehicle history**: earlier visits of the same car are found by plate or chassis number.
- **Works offline**: a card saved without a connection is sent when the connection returns.
- **Notifications** when a colleague adds a card, on the phone and in the browser.
- **Branches**: staff see the cards of their own branch; admins see all of them.

## Built with

- Flutter (Android app and web portal, one codebase)
- Node.js, TypeScript and Fastify (API)
- MongoDB
