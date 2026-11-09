# Logging in and signing up

Cloudora is a Telegram client. Telegram itself checks every login, so **no third-party app can log
you in without a Telegram verification**: not Cloudora, and not any other client. What Cloudora does
to make it as light as possible:

| Method | What you do |
|---|---|
| **QR code** (fastest) | On a device where Telegram is already logged in: Settings -> Devices -> Link Desktop Device, scan the code. Nothing to type. |
| Phone number + code | Telegram sends the code to your Telegram app (or SMS). |
| E-mail code | If Telegram asks for it, enter your e-mail address, then the code Telegram e-mails you. |
| Two-step password | If you set one in Telegram. |
| **Sign up** | Enter the number; if it has no Telegram account, Cloudora asks for your name and creates it. Telegram still sends a code to that number first. |

## What is not possible (and why)
* **Login or sign-up with only a number or an e-mail and no code from Telegram.** Telegram's servers
  decide who is allowed in. A separate Cloudora-only account would need our own server and would no
  longer be "your own Telegram account as the cloud". It is not planned.
* The code is **never** read, stored or sent anywhere except to Telegram.
