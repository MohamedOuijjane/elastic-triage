package dev.elastictriage.adapter.in.web;

import java.io.IOException;

/** Raised while reading a request body that exceeds the limit. */
class PayloadTooLargeException extends IOException {

  PayloadTooLargeException() {
    super("request body too large");
  }
}
