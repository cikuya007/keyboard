package com.cikuya.keyboard;

import android.inputmethodservice.InputMethodService;

public class KBoard extends InputMethodService {

    @Override
    public boolean onEvaluateInputViewShown() {
        return false;
    }

    @Override
    public boolean onShowInputRequested(int flags, boolean configChange) {
        return false;
    }
}
