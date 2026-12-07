package com.diamate.backend.service;

import com.diamate.backend.exception.InvalidFieldException;

/** The "q" of the admin's list screens: a case-insensitive "contains" search with LIKE. */
final class SearchText {

    /** Longer than any name or email a search could mean: a mistake (400). */
    static final int MAX_LENGTH = 100;

    private SearchText() {
    }

    /**
     * q trimmed and turned into a "contains" LIKE pattern whose escape character is \. % and _ typed by the admin are
     * plain characters, not wildcards. null when q is null or blank (no text filter).
     */
    static String likePattern(String q) {
        String text = q == null ? null : q.trim();
        if (text == null || text.isEmpty()) {
            return null;
        }
        if (text.length() > MAX_LENGTH) {
            throw new InvalidFieldException("q", "Search text must be at most " + MAX_LENGTH + " characters");
        }
        // \ first, so the escapes added for % and _ are not escaped again.
        return "%" + text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%";
    }
}
