// Sign-up form component (fixture).
import { showFieldError, clearFieldError } from './signup-form-errors.js';

export function initSignupForm(form) {
  const email = form.querySelector('input[name="email"]');
  email.addEventListener('input', () => clearFieldError(email));
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    const res = await fetch(form.action, { method: 'POST', body: new FormData(form) });
    if (res.status === 409) {
      // TODO: duplicate email currently has no visible feedback
      return;
    }
    if (!res.ok) showFieldError(email, 'Something went wrong. Please try again.');
  });
}
