package dev.elastictriage.adapter.in.web;

/** An invalid field of a request. */
public record FieldProblem(String field, String message) {}
