# Show error when sign-up email is already registered (ADO #12345)

**Type:** User Story
**State:** New

## Description

When a visitor tries to sign up with an email address that already has an
account, the sign-up form currently does nothing visible. Show an error text
directly below the email field of the sign-up form.

## Acceptance Criteria

1. Given a visitor enters an email address that is already registered, when
   they submit the sign-up form, then the text
   "This email address is already registered." is shown directly below the
   email field.
2. The error text uses the existing form error style of the sign-up form.
3. The error text disappears when the visitor changes the email field.

## Comments

_(none)_
