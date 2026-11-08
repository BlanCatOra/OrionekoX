package org.telegram.ox.ui.chat;
/** Same foreground runner with a short deadline for deterministic timeout QA. */
public final class OxShortWorkflowQaService extends org.telegram.ox.OxWorkflowService {
    @Override protected long timeoutMillis(){return 1800;}
}
