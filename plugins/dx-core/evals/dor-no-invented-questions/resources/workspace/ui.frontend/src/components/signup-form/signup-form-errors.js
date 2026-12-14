// Shared field error helper of the sign-up form (fixture).
export function showFieldError(field, text) {
  const el = document.createElement('p');
  el.className = 'signup-form__error';
  el.textContent = text;
  field.insertAdjacentElement('afterend', el);
}

export function clearFieldError(field) {
  const next = field.nextElementSibling;
  if (next && next.classList.contains('signup-form__error')) next.remove();
}
