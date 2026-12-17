package com.lanclip.app;

/** Typed API failure; carries the protocol error code and HTTP status for logging/mapping. */
public final class ApiException extends Exception {

    public enum Kind {
        NETWORK,
        TIMEOUT,
        INVALID_CODE,
        RATE_LIMITED,
        FORBIDDEN_NETWORK,
        UNAUTHORIZED,
        TOO_LARGE,
        UNSUPPORTED_MEDIA,
        BAD_REQUEST,
        NOT_FOUND,
        METHOD_NOT_ALLOWED,
        SERVER,
        BAD_RESPONSE,
        PROTOCOL,
        NOT_PAIRED,
        UNKNOWN
    }

    public final Kind kind;
    public final int httpStatus;
    public final String errorCode;

    public ApiException(Kind kind, String message) {
        this(kind, 0, "", message, null);
    }

    public ApiException(Kind kind, int httpStatus, String errorCode, String message) {
        this(kind, httpStatus, errorCode, message, null);
    }

    public ApiException(Kind kind, int httpStatus, String errorCode, String message, Throwable cause) {
        super(message, cause);
        this.kind = kind;
        this.httpStatus = httpStatus;
        this.errorCode = errorCode == null ? "" : errorCode;
    }

    /** Short, secret-free description suitable for logs. */
    public String describeForLog() {
        return "kind=" + kind + " http=" + httpStatus + " error=" + (errorCode.isEmpty() ? "-" : errorCode);
    }
}
