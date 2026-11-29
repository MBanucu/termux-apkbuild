package com.example.apkbuildlibnor;

/** A library class that does not reference the generated R, so the AAR can be
    built with --no-r-class; screenstream's library is the same shape. */
public final class Plain {
    private Plain() {
    }

    public static String name() {
        return "plain";
    }
}
