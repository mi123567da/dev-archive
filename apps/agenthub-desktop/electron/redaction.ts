const SECRET_PATTERNS = [
  /(authorization\s*:\s*(?:bearer\s+)?)[^\s,;]+/gi,
  /((?:api[_-]?key|token|secret|password)\s*[=:]\s*)[^\s,;&]+/gi,
  /([?&](?:api[_-]?key|token|secret|password)=)[^&#\s]+/gi,
]

export function redact(input: string): string {
  return SECRET_PATTERNS.reduce((value, pattern) => value.replace(pattern, '$1[REDACTED]'), input)
}
