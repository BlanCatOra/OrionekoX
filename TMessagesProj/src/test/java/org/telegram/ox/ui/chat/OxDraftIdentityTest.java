package org.telegram.ox.ui.chat;

import org.junit.Test;
import org.telegram.ox.OxChatEntry;
import static org.junit.Assert.*;

public class OxDraftIdentityTest {
    private static OxChatEntry quote(String id,String text){OxChatEntry q=new OxChatEntry("assistant",text,10);q.id=id;return q;}
    @Test public void unacknowledgedSameIntentRetainsId(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare(" hello α🙂 ",null);assertEquals(id,d.prepare(" hello α🙂 ",null));}
    @Test public void whitespaceAndNewlinesArePartOfTheIntent(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("one\ntwo ",null);assertNotEquals(id,d.prepare("one\ntwo",null));}
    @Test public void changingBodyCreatesNewIntent(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("one",null);assertNotEquals(id,d.prepare("two",null));}
    @Test public void differentQuoteTargetCannotReuseOldId(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("body",quote("a","same"));assertNotEquals(id,d.prepare("body",quote("b","same")));}
    @Test public void quoteEditChangesTheIntentEvenWithSameTarget(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("body",quote("a","old"));assertNotEquals(id,d.prepare("body",quote("a","edited")));}
    @Test public void presentationMetadataDoesNotChangeQuoteIdentity(){OxDraftIdentity d=new OxDraftIdentity();OxChatEntry q=quote("a","body");String id=d.prepare("reply",q);q.tags="★";q.sender="renamed";assertEquals(id,d.prepare("reply",q));}
    @Test public void confirmationAllowsAnotherIntentWithIdenticalText(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("repeat",null);d.accepted(id);assertNull(d.pendingId());assertNotEquals(id,d.prepare("repeat",null));}
    @Test public void unrelatedAckCannotClearPendingIntent(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("body",null);d.accepted("other");assertEquals(id,d.prepare("body",null));}
    @Test public void pendingIdRestoresWithoutDuplicatingBodyInState(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("PRIVATE_BODY_MARKER",quote("target","PRIVATE_QUOTE_MARKER"));String saved=d.save();assertFalse(saved.contains("PRIVATE_BODY_MARKER"));assertFalse(saved.contains("PRIVATE_QUOTE_MARKER"));OxDraftIdentity restored=new OxDraftIdentity();restored.restore(saved);assertEquals(id,restored.prepare("PRIVATE_BODY_MARKER",quote("target","PRIVATE_QUOTE_MARKER")));}
    @Test public void malformedOrFutureStateDoesNotCrashOrAdoptBadIdentity(){for(String raw:new String[]{null,"broken","{}","{\"v\":2}","{\"v\":1,\"id\":\"bad\",\"fingerprint\":\"bad\"}"}){OxDraftIdentity d=new OxDraftIdentity();d.restore(raw);assertNull(d.pendingId());assertNotNull(d.prepare("body",null));}}
    @Test public void separateComposersAndExplicitAbandonmentDoNotDeduplicateNewIntents(){OxDraftIdentity a=new OxDraftIdentity(),b=new OxDraftIdentity();String id=a.prepare("same",null);assertNotEquals(id,b.prepare("same",null));a.clear();assertNotEquals(id,a.prepare("same",null));}
    @Test public void utf16FingerprintDoesNotCollapseDifferentMalformedSurrogates(){OxDraftIdentity d=new OxDraftIdentity();String id=d.prepare("\uD800",null);assertNotEquals(id,d.prepare("\uD801",null));}
}
