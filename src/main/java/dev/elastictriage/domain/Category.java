package dev.elastictriage.domain;

/** Ticket categories. Declaration order is the tie-break priority, highest first. */
public enum Category {
  SECURITY,
  BILLING,
  TECHNICAL,
  /** Fallback when no rule matches. */
  OTHER
}
