// src/utils/documentNormalization.js
// Normalización documental centralizada (DNI 7-8 dígitos y CUIT/CUIL personal 11 dígitos)
// Compatible con OSSUM COR: representación canónica de 8 dígitos para comparación.

const PERSONAL_CUIT_PREFIXES = new Set(['20', '23', '24', '27']);
const CUIT_WEIGHTS = [5, 4, 3, 2, 7, 6, 5, 4, 3, 2];

/**
 * Valida el dígito verificador módulo 11 de un CUIT/CUIL argentino de 11 dígitos.
 * @param {string} digits11
 * @returns {boolean}
 */
export function isValidCuitCheckDigit(digits11) {
  if (!/^\d{11}$/.test(digits11)) return false;
  let sum = 0;
  for (let i = 0; i < 10; i++) {
    sum += Number(digits11[i]) * CUIT_WEIGHTS[i];
  }
  const mod = 11 - (sum % 11);
  const expected = mod === 11 ? 0 : mod === 10 ? 9 : mod;
  return Number(digits11[10]) === expected;
}

/**
 * Normaliza un documento argentino (DNI o CUIT/CUIL personal).
 * @param {string | number | null | undefined} raw
 * @returns {{
 *   valid: boolean,
 *   kind: 'dni' | 'cuit' | 'invalid',
 *   rawDigits: string,
 *   dniStorage: string | null,
 *   dniCanonical8: string | null,
 *   cuit: string | null,
 *   cuitValid: boolean | null,
 *   reason: string | null
 * }}
 */
export function normalizeDocument(raw) {
  const rawDigits = String(raw ?? '').replace(/\D/g, '');

  if (!rawDigits) {
    return {
      valid: false,
      kind: 'invalid',
      rawDigits: '',
      dniStorage: null,
      dniCanonical8: null,
      cuit: null,
      cuitValid: null,
      reason: 'empty',
    };
  }

  // CUIT/CUIL personal de 11 dígitos (prefijos 20, 23, 24, 27)
  if (rawDigits.length === 11) {
    const prefix = rawDigits.slice(0, 2);
    if (!PERSONAL_CUIT_PREFIXES.has(prefix)) {
      return {
        valid: false,
        kind: 'invalid',
        rawDigits,
        dniStorage: null,
        dniCanonical8: null,
        cuit: rawDigits,
        cuitValid: false,
        reason: 'unsupported_cuit_prefix',
      };
    }

    const cuitValid = isValidCuitCheckDigit(rawDigits);
    if (!cuitValid) {
      return {
        valid: false,
        kind: 'invalid',
        rawDigits,
        dniStorage: null,
        dniCanonical8: null,
        cuit: rawDigits,
        cuitValid: false,
        reason: 'invalid_cuit_check_digit',
      };
    }

    const middle8 = rawDigits.slice(2, 10);
    const dniStorage = middle8.replace(/^0+/, '') || '0';
    if (dniStorage.length < 7 || dniStorage.length > 8) {
      return {
        valid: false,
        kind: 'invalid',
        rawDigits,
        dniStorage: null,
        dniCanonical8: null,
        cuit: rawDigits,
        cuitValid: true,
        reason: 'invalid_embedded_dni_length',
      };
    }

    return {
      valid: true,
      kind: 'cuit',
      rawDigits,
      dniStorage,
      dniCanonical8: middle8,
      cuit: rawDigits,
      cuitValid: true,
      reason: null,
    };
  }

  // DNI de 7 u 8 dígitos (puede venir con ceros iniciales en cadenas de 8)
  const stripped = rawDigits.replace(/^0+/, '');
  if (rawDigits.length >= 7 && rawDigits.length <= 8 && stripped.length >= 7 && stripped.length <= 8) {
    return {
      valid: true,
      kind: 'dni',
      rawDigits,
      dniStorage: stripped,
      dniCanonical8: stripped.padStart(8, '0'),
      cuit: null,
      cuitValid: null,
      reason: null,
    };
  }

  return {
    valid: false,
    kind: 'invalid',
    rawDigits,
    dniStorage: null,
    dniCanonical8: null,
    cuit: null,
    cuitValid: null,
    reason: 'invalid_length',
  };
}

/**
 * Compara si dos documentos representan la misma identidad documental (DNI o CUIT personal válido).
 * No considera equivalentes documentos que difieran en un dígito.
 */
export function areDocumentsEquivalent(docA, docB) {
  const a = normalizeDocument(docA);
  const b = normalizeDocument(docB);
  if (!a.valid || !b.valid) return false;
  return a.dniCanonical8 === b.dniCanonical8;
}

/**
 * Formatea un DNI para lectura humana (ej: 32.704.238 o 7.123.456).
 */
export function formatDniDisplay(raw) {
  const norm = normalizeDocument(raw);
  const digits = norm.dniStorage || String(raw ?? '').replace(/\D/g, '');
  if (!digits) return '';
  if (digits.length <= 3) return digits;
  if (digits.length <= 6) {
    return `${digits.slice(0, digits.length - 3)}.${digits.slice(-3)}`;
  }
  return `${digits.slice(0, digits.length - 6)}.${digits.slice(-6, -3)}.${digits.slice(-3)}`;
}
