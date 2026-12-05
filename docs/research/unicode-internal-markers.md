# Audit of @@#### Markers for Unicode-Internal

This document catalogs all `@@####` markers in the source code to facilitate the graduation of the 'Not yet specified' section of the wayfinder map #185.

## redisplay_font

- `src/event-Xt.c:999`:   /* @@#### Add support for 0xFE?? and 0xFF?? keysyms
- `src/glyphs-x.c:2388`:   /* @@#### This is majorly bogus.  We are just returning the first font
- `src/glyphs-x.c:2422`:     /* @@#### Fix me.  This should extract all fonts.  These should somehow
- `src/fontcolor.c:1590`:    directly onto a font; it's used esp. under Windows.  @@#### We need to


## generic_fixme

- `src/mule-ccl.c:1389`: 			    /* @@#### This is extremely bogus and should
- `src/mule-ccl.c:1396`: 			       @@#### Think about the values stored here
- `src/mule-ccl.c:1515`: 		/* @@#### Is it correct that we have the arguments reversed
- `src/mule-ccl.c:1521`: 		/* [@@#### Is USE_PRIVATE correct? or should I fail?] 
- `src/mule-ccl.c:1532`: 		/* [@@#### Is UNICODE_OFFICIAL_ONLY correct?]
- `src/mule-ccl.c:2317`:   /* @@#### allow buffer to be specified */
- `src/mule-ccl.c:2394`:   /* @@#### allow buffer to be specified */
- `src/buffer.h:942`: /* @@####
- `src/lisp.h:86`:    @@#### marks places that need work to get Unicode-internal working,
- `src/mule-charset.c:120`: /* @@#### If you really do this, you'd have to change
- `src/mule-charset.c:688`:     /* @@#### Why shouldn't this be a list? */
- `src/mule-charset.c:794`:   assert (!NILP (name)); /* @@#### to figure out what's going on */
- `src/mule-charset.c:1916`:   /* @@####
- `src/glyphs-msw.c:1820`:       /* @@#### fix me */
- `src/mule-coding.c:1319`: 			   the next character as G.]] @@#### FIXME, I (ben)
- `src/mule-coding.c:1805`: /* @@#### NOTE: We should implement extended segments in compound text.
- `src/mule-coding.c:3026`: 	     @@#### Do we really want to do this? */
- `src/redisplay-x.c:626`:       /* @@#### This is extremely bogus.  We want it to substitute the
- `src/text.c:1726`: /* @@#### This is a big kludge.  It could fail, e.g., if the predicate in
- `src/regex.c:4497`: 		   character values increase.  @@#### This is a fairly
- `src/regex.c:4584`: 		   @@#### WARNING! In order to determine whether we are the
- `src/redisplay-msw.c:97`:         /* @@#### fix me */
- `src/redisplay-msw.c:985`:     /* @@#### fix me */
- `src/redisplay-msw.c:1000`: 	  /* @@#### fix me */
- `src/redisplay-msw.c:1026`: 	      /* @@#### fix me */
- `src/specifier.c:822`:    return current buffer. @@#### Maybe we should use the buffer of the
- `src/specifier.c:831`:     /* @@#### See comments above */
- `src/unicode.c:1147`:     /* @@#### Is UNICODE_ALLOW_PRIVATE correct here?  If so, replace with
- `src/unicode.c:1429`:  @@####
- `src/unicode.c:2995`:   /* @@####
- `src/chartab.c:2272`:   /* @@#### fix me */
- `src/redisplay.c:1058`:       /* @@#### fix me */
- `src/mule-wnnfns.c:1965`: 		    /* @@#### Correct? */
- `src/mule-wnnfns.c:1987`: 	    /* @@#### Something very strange about this */
- `src/redisplay-xlike-inc.c:214`:     /* @@#### fix me */
- `src/redisplay-xlike-inc.c:229`: 	  /* @@#### fix me */
- `src/redisplay-xlike-inc.c:256`: 	      /* @@#### fix me */
- `src/fontcolor-msw.c:1503`:     /* @@#### This needs major fixing.  We need to be passed the character,


## coding_system

- `src/mule-ccl.c:1434`: 		    /* @@#### Get rid of 7-bit stuff */
- `src/mule-ccl.c:1469`: 		/* @@#### Get rid of 7-bit stuff */
- `src/mule-ccl.c:1497`: 		/* @@#### Get rid of 7-bit stuff */
- `src/mule-ccl.c:1542`: 		    /* @@#### This 7-bit stuff is awful, change it */
- `src/mule-ccl.c:1580`: 		    /* @@#### Get rid of 7-bit stuff */
- `src/mule-charset.c:435`:    unnecessary. @@#### In reality, any charset no bigger than 96x96 can be
- `src/mule-coding.c:544`: /* @@#### Need MBCS detector; but probably need to redo the whole detection
- `lisp/descr-text.el:963`: 	 ;; @@#### We've eliminated ccl-encode-to-ucs-2 and encode-as-utf-8.


## current_buffer

- `src/mule-coding.c:179`: 		/* @@#### current-buffer dependency */
- `src/mule-coding.c:3039`: 	      /* @@#### current_buffer dependency */
- `src/mule-coding.c:3929`: 	      /* @@#### current_buffer dependency */
- `src/lread.c:1734`:   /* @@#### current_buffer dependency */
- `src/unicode.c:3005`:   /* @@#### current_buffer dependency */
- `src/mule-wnnfns.c:2014`:       /* @@#### current_buffer dependency */


## error_handling

- `src/mule-coding.c:2793`: 		      /* @@#### Handle error differenly? Especially here! 
- `src/redisplay-x.c:541`:       /* @@#### This use of CONVERR_SUBSTITUTE is somewhat bogus.
- `src/intl-win32.c:2043`:   /* @@#### Need to properly handle errors here */
- `src/unicode.c:1541`:       /* @@#### Better error recovery? */
- `src/unicode.c:1547`:     /* @@#### Better error recovery? */
- `src/unicode.c:1549`:       /* @@#### Better error recovery? */
- `src/unicode.c:3004`:   /* @@#### What about errors? */
- `src/unicode.c:3747`: 		    /* @@#### CONVERR_SUCCEED is wrong, can't handle
- `src/file-coding.c:6033`:   /* @@#### Need to figure out how to properly deal with errors
- `src/file-coding.c:6102`:   /* @@#### Need to figure out how to properly deal with errors


## regex_unicode

- `src/regex.c:4755`: 	  /* @@#### To be correct, we need to set the fastmap for any
- `src/regex.c:4781`: 	  /* @@#### To be correct, we need to set the fastmap for any


## lisp_hack

- `lisp/mule/thai.el:48`: 	  ;;(input-method . "thai-kesmanee")@@#### not working in XEmacs quail
- `lisp/mule/korean.el:40`:    registries ["johab"] ;; @@#### FIXME
- `lisp/mule/mule-charset.el:1149`:    ;; @@#### FIXME This is not correct!!!!!!!!!!!!
- `lisp/mule/mule-charset.el:1201`:      ;; @@#### FIXME This is the X registry; is it right?
- `lisp/mule/general-late.el:75`: ;; Now, set the precedence list. @@#### There should be a better way.
- `lisp/mule/mule-category.el:241`:     ;;@@#### This messes up things because it has ASCII and other chars in it.
- `lisp/mule/mule-category.el:325`: ;; @@#### HACK FIXME.  The Unicode mappings for these double-width Kanji
- `lisp/code-init.el:402`: ;; !!####!! @@####The Lisp files should all be in UTF-8!!!  That way, all
- `lisp/compose.el:137`: ;; @@#### This should probably be integrated into general Unicode handling
- `lisp/coding.el:210`: 	;; @@#### This is a huge hack.  Fix it properly.


