/* Implements an elisp-programmable menubar -- Gtk interface.
   Copyright (C) 1993, 1994 Free Software Foundation, Inc.
   Copyright (C) 1995 Tinker Systems and INS Engineering Corp.
   Copyright (C) 2002, 2003 Ben Wing.

This file is part of XEmacs.

XEmacs is free software: you can redistribute it and/or modify it
under the terms of the GNU General Public License as published by the
Free Software Foundation, either version 3 of the License, or (at your
option) any later version.

XEmacs is distributed in the hope that it will be useful, but WITHOUT
ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
for more details.

You should have received a copy of the GNU General Public License
along with XEmacs.  If not, see <http://www.gnu.org/licenses/>. */

/* Synched up with: Not in FSF. */

/* created 16-dec-91 by jwz */

#include <config.h>
#include "lisp.h"

#include "buffer.h"
#include "commands.h"           /* zmacs_regions */
#include "device-impl.h"
#include "events.h"
#include "frame-impl.h"
#include "gui.h"
#include "opaque.h"
#include "window.h"
#include "window-impl.h"
#include "text.h"
#include "casetab.h"

#include "console-gtk-impl.h"
#include "ui-gtk.h"
#include "menubar.h"

#define MENUBAR_TYPE	0
#define SUBMENU_TYPE	1
#define POPUP_TYPE	2

#define XEMACS_MENU_DESCR_TAG g_quark_from_string ("xemacs::menu::description")
#define XEMACS_MENU_FILTER_TAG g_quark_from_string ("xemacs::menu::filter")
#define XEMACS_MENU_GUIID_TAG g_quark_from_string ("xemacs::menu::gui_id")
#define XEMACS_MENU_FIRSTTIME_TAG g_quark_from_string ("xemacs::menu::first_time")
#define XEMACS_MENU_FRAME_TAG g_quark_from_string ("xemacs::menu::frame")
#define XEMACS_MENU_PREPOPULATED_TAG g_quark_from_string ("xemacs::menu::prepopulated")

static GtkWidget *menu_descriptor_to_widget_1 (Lisp_Object descr, GtkAccelGroup* accel_group);

#define FRAME_GTK_MENUBAR_DATA(f) (FRAME_GTK_DATA (f)->menubar_data)
#define XFRAME_GTK_MENUBAR_DATA_LASTBUFF(f) XCAR (FRAME_GTK_MENUBAR_DATA (f))
#define XFRAME_GTK_MENUBAR_DATA_UPTODATE(f) XCDR (FRAME_GTK_MENUBAR_DATA (f))


static GtkWidget *
gtk_xemacs_menubar_new (struct frame *f)
{
  GtkWidget *menubar = gtk_menu_bar_new ();
  gtk_widget_set_name (menubar, "menubar");
  g_object_set_qdata (G_OBJECT (menubar), XEMACS_MENU_FRAME_TAG, f);
  return (GTK_WIDGET (menubar));
}


/* Converting from XEmacs to GTK representation */
static Lisp_Object
menu_name_to_accelerator (Lisp_Object string)
{
  const Ibyte *name = XSTRING_DATA (string);
  const Ibyte *end = name + XSTRING_LENGTH (string);

  while (name < end)
    {
      if (itext_ichar_eql (name, '%'))
        {
          INC_IBYTEPTR (name);
          if (name == end)
            {
              return Qnil;
            }

          if (itext_ichar_eql (name, '_'))
            {
              Ichar accelerator;

              INC_IBYTEPTR (name);
              if (name == end)
                {
                  return Qnil;
                }

              accelerator = DOWNCASE (0, itext_ichar (name));

              return make_char (accelerator);
            }
        }
      INC_IBYTEPTR (name);
    }
  return Qnil;
}

static void __activate_menu(GtkMenuItem *, gpointer);

/* Populate the submenu of the menubar item CHILD, before GTK maps it.

   GTK3 maps a menubar item's submenu from its button-press / key-nav
   class handler -- before the item's "activate" signal reaches
   __activate_menu -- and a menu that is already mapped does not grow
   to fit items appended later.  On the first activation the popup
   therefore appeared as a small empty box (the placeholder item
   hidden, the real items appended after the map) until the menu was
   opened again.  Fill the submenu in from a user handler that runs
   before GTK's class handler: the menubar's button-press-event (a
   RUN_LAST signal), the menubar's enter-notify-event (hover-switch to
   a neighbouring item while a menu is open), the key-press-event of an
   open top-level submenu (arrow-key menubar navigation) and the
   window's key-press-event (F10).

   Skips items that have no submenu, are insensitive (GTK will not
   open them, so a mark set here would never be consumed), and items
   whose submenu is already mapped (pressing the item of an open menu
   closes it; rebuilding the visible menu there is pointless). */
static void
populate_menubar_item (GtkWidget *child)
{
  GtkWidget *submenu = gtk_menu_item_get_submenu (GTK_MENU_ITEM (child));
  GUI_ID id;

  if (!submenu || !gtk_widget_get_sensitive (child)
      || gtk_widget_get_mapped (submenu))
    return;

  /* Drop any stale mark first:  __activate_menu would otherwise take
     it for the mark of this activation and skip the population. */
  g_object_set_qdata (G_OBJECT (child), XEMACS_MENU_PREPOPULATED_TAG, NULL);
  id = (GUI_ID) GPOINTER_TO_UINT
    (g_object_get_qdata (G_OBJECT (child), XEMACS_MENU_GUIID_TAG));
  __activate_menu (GTK_MENU_ITEM (child), GUINT_TO_POINTER (id));
  g_object_set_qdata (G_OBJECT (child), XEMACS_MENU_PREPOPULATED_TAG,
                      GINT_TO_POINTER (1));
}

/* Populate the submenu of the menubar item at (X, Y) in menubar
   coordinates. */
static void
populate_menubar_item_at (GtkWidget *menubar, gdouble x, gdouble y)
{
  GList *children = gtk_container_get_children (GTK_CONTAINER (menubar));
  GList *l;

  for (l = children; l; l = l->next)
    {
      GtkWidget *child = GTK_WIDGET (l->data);
      GtkAllocation alloc;

      if (!GTK_IS_MENU_ITEM (child))
        continue;

      gtk_widget_get_allocation (child, &alloc);
      if (x < alloc.x || x >= alloc.x + alloc.width
          || y < alloc.y || y >= alloc.y + alloc.height)
        continue;

      populate_menubar_item (child);
      break;
    }

  g_list_free (children);
}

/* An event the menubar's pointer handlers receive carries coordinates
   relative to the window it landed on -- the menu item's own window,
   not the menubar.  Translate them via the window origins before
   hit-testing the menubar children. */
static void
populate_menubar_item_for_window (GtkWidget *menubar, GdkWindow *win,
                                  gdouble x, gdouble y)
{
  GdkWindow *mw = gtk_widget_get_window (menubar);

  if (win && mw)
    {
      int ex = 0, ey = 0, mx = 0, my = 0;
      gdk_window_get_origin (win, &ex, &ey);
      gdk_window_get_origin (mw, &mx, &my);
      populate_menubar_item_at (menubar, x + (ex - mx), y + (ey - my));
    }
}

static void
populate_menubar_item_for_event (GtkWidget *menubar, GdkEventButton *event)
{
  populate_menubar_item_for_window (menubar, event->window, event->x,
                                    event->y);
}

/* TRUE while some menubar item has a visible submenu -- a menu is
   open, so a hover on another item is a popup switch and GTK will
   map that item's submenu.  With no menu open GTK ignores the pointer
   over the menubar, and populating here would only set a mark no
   opening consumes. */
static gboolean
menubar_has_visible_submenu (GtkWidget *menubar)
{
  GList *children = gtk_container_get_children (GTK_CONTAINER (menubar));
  GList *l;
  gboolean visible = FALSE;

  for (l = children; l; l = l->next)
    {
      GtkWidget *submenu;

      if (!GTK_IS_MENU_ITEM (l->data))
        continue;
      submenu = gtk_menu_item_get_submenu (GTK_MENU_ITEM (l->data));
      if (submenu && gtk_widget_get_visible (submenu))
        {
          visible = TRUE;
          break;
        }
    }

  g_list_free (children);
  return visible;
}

/* With a menu open, moving the pointer onto a neighbouring menubar
   item switches the popup.  GTK gets there through the open menu's
   enter-notify class handler, which forwards the crossing event to the
   menubar (gtk_menu_shell_enter_notify):  the menubar's class handler
   then selects the hovered item and maps its submenu before the
   item's "activate" signal fires.  enter-notify-event is RUN_LAST, so
   this handler runs first and fills the submenu in; without it the
   hover popped up the 240x25 placeholder (reproduced 2026-12-31:
   click File -> populated, hover Edit -> empty, hover Edit again ->
   populated).  MOTION_NOTIFY never reaches the menubar (the grab
   widget swallows it), so only crossing events matter here. */
static gboolean
menubar_enter_notify_hook (GtkWidget *menubar, GdkEventCrossing *event,
                           gpointer UNUSED (user_data))
{
  if (event && event->window && menubar_has_visible_submenu (menubar))
    populate_menubar_item_for_window (menubar, event->window, event->x,
                                      event->y);
  return FALSE;
}

/* While a top-level submenu is open, GTK's keynav maps the next
   menubar item's submenu from the submenu's key-press class handler.
   Prepopulate the menubar neighbours of ITEM -- wrapping around, so
   whichever wrap behaviour GTK uses is covered -- before it does. */
static void
prepopulate_menubar_neighbors (GtkWidget *menubar, GtkWidget *item)
{
  GList *children = gtk_container_get_children (GTK_CONTAINER (menubar));
  GList *me = g_list_find (children, item);

  if (me)
    {
      if (me->prev)
        populate_menubar_item (GTK_WIDGET (me->prev->data));
      else
        populate_menubar_item (GTK_WIDGET (g_list_last (children)->data));
      if (me->next)
        populate_menubar_item (GTK_WIDGET (me->next->data));
      else
        populate_menubar_item (GTK_WIDGET (children->data));
    }

  g_list_free (children);
}

/* While a top-level submenu is open it owns the keyboard grab, so key
   events go to the submenu, whose key-press class handler performs the
   menubar navigation.  A user handler runs before that class handler
   (the signal is RUN_LAST), so fill in the neighbours being moved to.
   Nested submenus are skipped:  their item's parent is a GtkMenu. */
static gboolean
submenu_key_hook (GtkWidget *UNUSED (submenu), GdkEventKey *event,
                  gpointer user_data)
{
  GtkWidget *item = GTK_WIDGET (user_data);
  GtkWidget *menubar = gtk_widget_get_parent (item);

  if (event && menubar && GTK_IS_MENU_BAR (menubar)
      && (event->keyval == GDK_KEY_Left || event->keyval == GDK_KEY_Right
          || event->keyval == GDK_KEY_KP_Left
          || event->keyval == GDK_KEY_KP_Right))
    prepopulate_menubar_neighbors (menubar, item);
  return FALSE;
}

/* This is called when a menu is about to be shown... this is what
   does the delayed creation of the menu items.  We populate the
   submenu and away we go. */
static void
__maybe_destroy (GtkWidget *child, GtkWidget *UNUSED (precious))
{
  if (GTK_IS_MENU_ITEM (child))
    {
      if (gtk_widget_get_visible (child))
	{
	  /* If we delete the menu item that was 'active' when the
	     menu was cancelled, GTK gets upset because it tries to
	     remove the focus rectangle from a (now) dead widget.

	     This widget will eventually get killed because it will
	     not be visible the next time the window is shown.
	  */
	  gtk_widget_set_sensitive (child, FALSE);
	  gtk_widget_hide (child);
	}
      else
	{
	  gtk_widget_destroy (child);
	}
    }
}

/* If user_data != 0x00 then we are using a hook to build the menu. */
static void
__activate_menu(GtkMenuItem *item, gpointer user_data)
{
  Lisp_Object desc;
  gpointer force_clear;

  /* Already populated for this opening by the menubar's pre-class
     handler (populate_menubar_item_at):  nothing to do, and clearing
     the menu now would empty the popup that is already on screen. */
  if (g_object_get_qdata (G_OBJECT (item), XEMACS_MENU_PREPOPULATED_TAG))
    {
      g_object_set_qdata (G_OBJECT (item), XEMACS_MENU_PREPOPULATED_TAG, NULL);
      return;
    }

  force_clear = g_object_get_qdata (G_OBJECT (item),
                                    XEMACS_MENU_FIRSTTIME_TAG);
  g_object_set_qdata (G_OBJECT (item), XEMACS_MENU_FIRSTTIME_TAG, 0x00);

  /* Delete the old contents of the menu if we are the top level menubar */
  if (GTK_IS_MENU_BAR (gtk_widget_get_parent(GTK_WIDGET (item))) || force_clear)
    {
      GtkWidget *selected;
      GtkMenu *sub = GTK_MENU (gtk_menu_item_get_submenu (item));
      selected = gtk_menu_get_active (sub);

      gtk_container_foreach (GTK_CONTAINER (sub),
                            (GtkCallback) __maybe_destroy, selected);
    }
  else if (gtk_container_get_children (GTK_CONTAINER (gtk_menu_item_get_submenu (item))))
    {
      return;
    }

  desc = GET_LISP_FROM_VOID (g_object_get_qdata (G_OBJECT (item), XEMACS_MENU_DESCR_TAG));

  if (user_data)
    {
      GUI_ID id = (GUI_ID) GPOINTER_TO_UINT (g_object_get_qdata (G_OBJECT (item), XEMACS_MENU_GUIID_TAG));
      Lisp_Object hook_fn;
      struct gcpro gcpro1, gcpro2;

      hook_fn = GET_LISP_FROM_VOID (g_object_get_qdata (G_OBJECT (item), XEMACS_MENU_FILTER_TAG));

      GCPRO2 (desc, hook_fn);

      desc = call1 (hook_fn, desc);

      UNGCPRO;

      ungcpro_popup_callbacks (id);
      gcpro_popup_callbacks (id, desc);
    }

  /* Build the child widgets */
  for (; !NILP (desc); desc = Fcdr (desc))
    {
      GtkWidget *next = NULL;
      Lisp_Object child = Fcar (desc);

      if (NILP (child))	/* the partition */
	{
	  /* Signal an error here?  The NILP handling is handled a
             layer higher where appropriate */
	}
      else
	{
	  next = menu_descriptor_to_widget_1 (child, NULL);
          // gtk_menu_ensure_uline_accel_group (GTK_MENU (item->submenu)));
	}

      if (next)
        {
          gtk_widget_show_all (next);
          gtk_menu_shell_append (GTK_MENU_SHELL (gtk_menu_item_get_submenu (item)),
                                 next);
        }
    }
}

/* This is called whenever an item with a GUI_ID associated with it is
   destroyed.  This allows us to remove the references in gui-gtk.c
   that made sure callbacks and such were GCPRO-ed
*/
static void
__remove_gcpro_by_id (gpointer user_data, GObject *UNUSED (old))
{
  ungcpro_popup_callbacks ((GUI_ID) GPOINTER_TO_UINT (user_data));
}

/* GWeakNotify callback to destroy a widget. */
static void
__destroy_notify (gpointer user_data, GObject *UNUSED (old))
{
  assert (user_data != NULL);
  gtk_widget_destroy (GTK_WIDGET (user_data));
}

/* The text of a menu label without XEmacs's accelerator marker.
   "%_" marks the accelerator letter -- the marker is dropped and the
   letter kept -- and "%%" stands for a literal "%", as in
   `normalize-menu-text'.  Everything else, including a bare "_", is
   copied verbatim: with use-underline off there is no mnemonic to
   escape. */
static void
menu_label_text_without_accelerator (const Extbyte *name, Bytecount name_len,
                                     Extbyte *out, Bytecount out_len)
{
  Bytecount i = 0, j = 0;

  while (i < name_len && j + 1 < out_len)
    {
      if (name[i] == '%' && i + 1 < name_len)
	{
	  if (name[i + 1] == '_')
	    {
	      i += 2;               /* skip the "%_" marker */
	      if (i < name_len)
		out[j++] = name[i]; /* keep the accelerator letter */
	      i++;
	      continue;
	    }
	  if (name[i + 1] == '%')
	    {
	      out[j++] = '%';       /* "%%" is a literal "%" */
	      i += 2;
	      continue;
	    }
	}
      out[j++] = name[i++];
    }
  out[j] = '\0';
}

/* Remove the XEmacs menu accelerator representation from a UTF-8 string. */
static Extbyte *
remove_underscores (const Extbyte *name, Extbyte **dest_out,
                    Bytecount dest_len)
{
  int i,j;
  Extbyte *rval = *dest_out;

  for (i = 0, j = 0; name[i]; i++)
    {
      if (name[i]=='%') {
	i++;
	if (!(name[i]))
	  continue;

	if ((name[i] != '_') && (name[i] != '%'))
	  i--;
	else
	  continue;
      }
      rval[j++] = name[i];
    }

  if (j < dest_len)
    {
      rval[j] = '\0';
    }
  else
    {
      rval[dest_len - 1] = '\0';
    }

  return rval;
}

/* This converts an entire menu into a GtkMenuItem (with an attached
   submenu).  A menu is a list of (STRING [:keyword value]+ [DESCR]+)
   DESCR is either a list (meaning a submenu), a vector, or nil (if
   you include a :filter keyword) */
static GtkWidget *
menu_convert (Lisp_Object desc, GtkWidget *reuse,
	      GtkAccelGroup* menubar_accel_group)
{
  GtkWidget *menu_item = NULL;
  GtkWidget *submenu = NULL;
  Lisp_Object key, val;
  Lisp_Object include_p = Qnil, hook_fn = Qnil, config_tag = Qnil;
  Lisp_Object active_p = Qt;
  /* Lisp_Object accel; */
  int included_spec = 0;
  int active_spec = 0;

  if (STRINGP (XCAR (desc)))
    {
      if (!reuse)
	{
          Extbyte *desc_in_utf_8 = LISP_STRING_TO_EXTERNAL (XCAR (desc),
                                                            Qutf_8);
          Bytecount desc_len = strlen (desc_in_utf_8);
          Extbyte *converted = alloca_extbytes (1 + (desc_len * 2));
	  GtkWidget* accel_label = gtk_label_new (NULL);
	  gtk_widget_set_name (accel_label, "label");

          /* Menu items carry no GTK mnemonics: Alt is XEmacs's Meta
             key, and a mnemonic would steal either Alt+<key> (with the
             default mnemonic modifier) or, with the mnemonic modifier
             disabled, plain keystrokes.  Show the label with XEmacs's
             "%_" accelerator marker stripped instead; menus are
             reached by mouse and by the menu key bindings.  GNU
             Emacs's GTK build does the same
             (gtk_menu_item_new_with_label leaves use-underline FALSE);
             see docs/research/gtk-menu-mnemonics-and-meta.md. */
          menu_label_text_without_accelerator (desc_in_utf_8, desc_len,
                                               converted,
                                               1 + (desc_len * 2));

	  gtk_misc_set_alignment (GTK_MISC (accel_label), 0.0, 0.5);
          gtk_label_set_use_underline (GTK_LABEL (accel_label), FALSE);
#ifdef HAVE_GTK3
	  gtk_label_set_text (GTK_LABEL (accel_label), converted);
#endif
	  menu_item = gtk_menu_item_new ();
	  gtk_widget_set_name (menu_item, "menuitem");
	  gtk_container_add (GTK_CONTAINER (menu_item), accel_label);
	  gtk_widget_show (accel_label);
	}
      else
	{
	  menu_item = reuse;
	}

      submenu = gtk_menu_new ();
      gtk_widget_set_name (submenu, "menu");
      gtk_widget_show (menu_item);
      gtk_widget_show (submenu);

      /* Without this sometimes a submenu gets left on the screen -
      ** urk
      */
      if (GTK_MENU_ITEM (gtk_menu_item_get_submenu (GTK_MENU_ITEM (menu_item))))
	{
	  gtk_widget_destroy (GTK_WIDGET (gtk_menu_item_get_submenu (GTK_MENU_ITEM (menu_item))));
	}

      g_object_set_qdata (G_OBJECT (menu_item), XEMACS_MENU_FIRSTTIME_TAG,
			  (gpointer) 0x01);
      /* The fresh submenu replaces any previous one, so a prepopulation
         mark left from before a rebuild is stale. */
      g_object_set_qdata (G_OBJECT (menu_item), XEMACS_MENU_PREPOPULATED_TAG,
                          NULL);
      gtk_menu_item_set_submenu (GTK_MENU_ITEM (menu_item), submenu);
      g_signal_connect (G_OBJECT (submenu), "key-press-event",
                        G_CALLBACK (submenu_key_hook), menu_item);

      /* We put this bogus menu item in so that GTK does the right
      ** thing when the menu is near the screen border.
      **
      ** Aug 29, 2000
      */
      {
	GtkWidget *bogus_item = gtk_menu_item_new_with_label ("A suitably long label here...");

	g_object_set_qdata (G_OBJECT (menu_item), XEMACS_MENU_FIRSTTIME_TAG, (gpointer)0x01);
	gtk_widget_show_all (bogus_item);
	gtk_menu_shell_append (GTK_MENU_SHELL (submenu), bogus_item);
      }

      desc = Fcdr (desc);

      while (key = Fcar (desc), KEYWORDP (key))
	{
	  Lisp_Object cascade = desc;
	  desc = Fcdr (desc);
	  if (NILP (desc))
	    sferror ("keyword in menu lacks a value",
				 cascade);
	  val = Fcar (desc);
	  desc = Fcdr (desc);
	  if (EQ (key, Q_included) || EQ(key, Q_visible))
	    include_p = val, included_spec = 1;
	  else if (EQ (key, Q_config))
	    config_tag = val;
	  else if (EQ (key, Q_filter))
	    hook_fn = val;
	  else if (EQ (key, Q_active))
	    active_p = val, active_spec = 1;
	  else if (EQ (key, Q_accelerator))
	    {
#if 0
	      if ( SYMBOLP (val)
		   || CHARP (val))
		wv->accel = STORE_LISP_IN_VOID (val);
	      else
		invalid_argument ("bad keyboard accelerator", val);
#endif
	    }
	  else if (EQ (key, Q_label))
	    {
	      /* implement in 21.2 */
	    }
	  else
	    invalid_argument ("unknown menu cascade keyword", cascade);
	}

      g_object_set_qdata (G_OBJECT (menu_item), XEMACS_MENU_DESCR_TAG, STORE_LISP_IN_VOID (desc));
      g_object_set_qdata (G_OBJECT (menu_item), XEMACS_MENU_FILTER_TAG, STORE_LISP_IN_VOID (hook_fn));

      if ((!NILP (config_tag)
	   && NILP (Fmemq (config_tag, Vmenubar_configuration)))
	  || (included_spec &&
              NILP (IGNORE_MULTIPLE_VALUES (Feval (include_p)))))
	{
	  return (NULL);
	}

      if (active_spec)
        active_p = IGNORE_MULTIPLE_VALUES (Feval (active_p));

      gtk_widget_set_sensitive (GTK_WIDGET (menu_item), ! NILP (active_p));
    }
  else
    {
      invalid_argument ("menu name (first element) must be a string",
			   desc);
    }

  /* If we are reusing a widget, we need to make sure we clean
  ** everything up.
  */
  if (reuse)
    {
      gpointer id = g_object_get_qdata (G_OBJECT (reuse), XEMACS_MENU_GUIID_TAG);

      if (id)
	{
	  /* If the menu item had a GUI_ID that means it was a filter menu */
	  __remove_gcpro_by_id (id, NULL);
	  g_signal_handlers_disconnect_by_func (G_OBJECT (reuse),
                                                (gpointer)__activate_menu,
                                                (gpointer) 0x01);
	}
      else
	{
	  g_signal_handlers_disconnect_by_func (G_OBJECT (reuse),
						(gpointer)__activate_menu,
                                                NULL);
	}

#ifdef HAVE_GTK2
      gtk_menu_item_set_right_justified (GTK_MENU_ITEM (reuse), FALSE);
#endif
    }

  if (NILP (hook_fn))
    {
      /* Generic menu builder */
      assert (g_signal_connect (G_OBJECT (menu_item), "activate",
                                G_CALLBACK (__activate_menu),
                                NULL));
    }
  else
    {
      GUI_ID id = new_gui_id ();

      g_object_set_qdata (G_OBJECT (menu_item), XEMACS_MENU_GUIID_TAG,
                          GUINT_TO_POINTER (id));

      /* Make sure we gcpro the menu descriptions */
      gcpro_popup_callbacks (id, desc);
      g_object_weak_ref (G_OBJECT (menu_item), __remove_gcpro_by_id,
			  GUINT_TO_POINTER (id));

      assert (g_signal_connect (G_OBJECT (menu_item), "activate",
                                G_CALLBACK (__activate_menu),
                                GUINT_TO_POINTER (0x01)));
    }

  return (menu_item);
}

/* Called whenever a button, radio, or toggle is selected in the menu */
static void
__generic_button_callback (GtkMenuItem *item, gpointer user_data)
{
  Lisp_Object callback, function, data, channel;

  channel = wrap_frame (gtk_widget_to_frame (GTK_WIDGET (item)));

  callback = GET_LISP_FROM_VOID (user_data);

  get_gui_callback (callback, &function, &data);

  signal_special_gtk_user_event (channel, function, data);
}

/* Convert a single menu item descriptor to a suitable GtkMenuItem */
/* This function cannot GC.
   It is only called from menu_item_descriptor_to_widget_value, which
   prohibits GC. */
static GtkWidget *
menu_descriptor_to_widget_1 (Lisp_Object descr, GtkAccelGroup* accel_group)
{
  if (STRINGP (descr))
    {
      /* It is a separator.  Unfortunately GTK does not allow us to
         specify what our separators look like, so we can't do all the
         fancy stuff that the X code does.
      */
      GtkWidget *sep = gtk_separator_menu_item_new ();
      gtk_widget_set_name (sep, "separator");
      return sep;
    }
  else if (LISTP (descr))
    {
      /* It is a submenu */
      return (menu_convert (descr, NULL, accel_group));
    }
  else if (VECTORP (descr))
    {
      /* An actual menu item description!  This gets yucky. */
      Lisp_Object name       = Qnil;
      Lisp_Object callback   = Qnil;
      Lisp_Object suffix     = Qnil;
      Lisp_Object active_p   = Qt;
      Lisp_Object include_p  = Qt;
      Lisp_Object selected_p = Qnil;
      Lisp_Object keys       = Qnil;
      Lisp_Object style      = Qnil;
      Lisp_Object config_tag = Qnil;
      Lisp_Object accel = Qnil;
      GtkWidget *main_label = NULL;
      Elemcount length = XVECTOR_LENGTH (descr);
      Lisp_Object *contents = XVECTOR_DATA (descr);
      int plist_p;
      int selected_spec = 0, included_spec = 0;
      GtkWidget *widget = NULL;
      guint accel_key = 0;

      if (length < 2)
	sferror ("button descriptors must be at least 2 long", descr);

      /* length 2:		[ "name" callback ]
	 length 3:		[ "name" callback active-p ]
	 length 4:		[ "name" callback active-p suffix ]
	 or			[ "name" callback keyword  value  ]
	 length 5+:		[ "name" callback [ keyword value ]+ ]
      */
      plist_p = (length >= 5 || (length > 2 && KEYWORDP (contents [2])));
      
      if (!plist_p && length > 2)
	/* the old way */
	{
	  name = contents [0];
	  callback = contents [1];
	  active_p = contents [2];
	  if (length == 4)
	    suffix = contents [3];
	}
      else
	{
	  /* the new way */
	  int i;
	  if (length & 1)
	    sferror ("button descriptor has an odd number of keywords and values",
                     descr);

	  name = contents [0];
	  callback = contents [1];
	  for (i = 2; i < length;)
	    {
	      Lisp_Object key = contents [i++];
	      Lisp_Object val = contents [i++];
	      if (!KEYWORDP (key))
		invalid_argument_2 ("not a keyword", key, descr);

	      if      (EQ (key, Q_active))   active_p   = val;
	      else if (EQ (key, Q_suffix))   suffix     = val;
	      else if (EQ (key, Q_keys))     keys       = val;
	      else if (EQ (key, Q_key_sequence))  ; /* ignored for FSF compat */
	      else if (EQ (key, Q_label))  ; /* implement for 21.0 */
	      else if (EQ (key, Q_style))    style      = val;
	      else if (EQ (key, Q_selected)) selected_p = val, selected_spec = 1;
	      else if (EQ (key, Q_included)) include_p  = val, included_spec = 1;
	      else if (EQ (key, Q_config))	 config_tag = val;
	      else if (EQ (key, Q_accelerator))
		{
		  if ( SYMBOLP (val) || CHARP (val))
		    accel = val;
		  else
		    invalid_argument ("bad keyboard accelerator", val);
		}
	      else if (EQ (key, Q_filter))
		sferror(":filter keyword not permitted on leaf nodes", descr);
	      else
		invalid_argument_2 ("unknown menu item keyword", key, descr);
	    }
	}

#ifdef HAVE_MENUBARS
      if ((!NILP (config_tag) && NILP (Fmemq (config_tag, Vmenubar_configuration)))
	  || (included_spec && NILP (IGNORE_MULTIPLE_VALUES (Feval (include_p)))))

	{
	  /* the include specification says to ignore this item. */
	  return 0;
	}
#endif /* HAVE_MENUBARS */

      CHECK_STRING (name);

      if (NILP (accel))
	accel = menu_name_to_accelerator (name);

      if (!NILP (suffix))
        suffix = IGNORE_MULTIPLE_VALUES (Feval (suffix));


      if (!separator_string_p (XSTRING_DATA (name)))
	{
          DECLARE_EISTRING (label);
	  Extbyte *extlabel = NULL;
          Bytecount extlabel_len;

	  if (STRINGP (suffix) && XSTRING_LENGTH (suffix))
	    {
              eicpy_lstr (label, name);
              eicat_ch (label, ' ');
              eicat_lstr (label, suffix);
              eicat_ch (label, ' ');
	    }
	  else
	    {
              eicpy_lstr (label, name);
              eicat_ch (label, ' ');
	    }

          eito_external (label, Qutf_8);
          extlabel_len = 1 + (2 * eiextlen (label));
          extlabel = alloca_extbytes (extlabel_len);
          /* No mnemonics here either -- see the comment in
             menu_convert. */
          menu_label_text_without_accelerator (eiextdata (label),
                                               eiextlen (label), extlabel,
                                               extlabel_len);
	  main_label = gtk_label_new (NULL);
	  gtk_widget_set_name (main_label, "label");
          gtk_label_set_label (GTK_LABEL (main_label), extlabel);
	  /* accel_key = */
          gtk_label_set_use_underline (GTK_LABEL (main_label), FALSE);
	}

      /* Evaluate the selected and active items now */
      if (selected_spec)
	{
	  if (NILP (selected_p) || EQ (selected_p, Qt))
	    {
	      /* Do nothing */
	    }
	  else
	    {
              selected_p = IGNORE_MULTIPLE_VALUES (Feval (selected_p));
	    }
	}

      if (NILP (active_p) || EQ (active_p, Qt))
	{
	  /* Do Nothing */
	}
      else
	{
          active_p = IGNORE_MULTIPLE_VALUES (Feval (active_p));
	}

      if (0 || 
#ifdef HAVE_MENUBARS
	  menubar_show_keybindings
#endif
	  )
	{
	  /* Need to get keybindings */
	  if (!NILP (keys))
	    {
	      /* User-specified string to generate key bindings with */
	      CHECK_STRING (keys);

	      keys = Fsubstitute_command_keys (keys);
	    }
	  else if (SYMBOLP (callback))
	    {
	      Ibyte buf[64];
	      /* #### Warning, dependency here on current_buffer and point */
	      Bytecount blen
		= where_is_to_Ibyte (callback, buf, sizeof (buf));

	      if (blen > 0)
		{
		  keys = make_string (buf, blen);
		}
	      else
		{
		  keys = Qnil;
		}
	    }
	}

      /* Now we get down to the dirty business of creating the widgets */
      if (NILP (style) || EQ (style, Qtext) || EQ (style, Qbutton))
	{
	  /* A normal menu item */
	  widget = gtk_menu_item_new ();
	  gtk_widget_set_name (widget, "menuitem");
	}
      else if (EQ (style, Qtoggle) || EQ (style, Qradio))
	{
	  /* They are radio or toggle buttons.

	     XEmacs' menu descriptions are fairly lame in that they do
	     not have the idea of a 'group' of radio buttons.  They
	     are exactly like toggle buttons except that they get
	     drawn differently.

	     GTK rips us a new one again.  If you have a radio button
	     in a group by itself, it always draws it as highlighted.
	     So we dummy up and create a second radio button that does
	     not get added to the menu, but gets invisibly set/unset
	     when the other gets unset/set.  *sigh*

	  */
	  if (EQ (style, Qradio))
	    {
	      GtkWidget *dummy_sibling = NULL;
	      GSList *group = NULL;

	      dummy_sibling = gtk_radio_menu_item_new (group);
	      group = gtk_radio_menu_item_get_group (GTK_RADIO_MENU_ITEM (dummy_sibling));
	      widget = gtk_radio_menu_item_new (group);
	      gtk_widget_set_name (widget, "radiobutton");

	      /* We need to notice when the 'real' one gets destroyed
                 so we can clean up the dummy as well. */
	      g_object_weak_ref (G_OBJECT (widget),
                                 __destroy_notify, dummy_sibling);
	    }
	  else
	    {
	      widget = gtk_check_menu_item_new ();
	      gtk_widget_set_name (widget, "checkbutton");
	    }

	  /* What horrible defaults you have GTK dear!  The default
	    for a toggle menu item is to not show the toggle unless it
	    is turned on or actively highlighted.  How absolutely
	    hideous. */
#ifdef HAVE_GTK2
	  gtk_check_menu_item_set_show_toggle (GTK_CHECK_MENU_ITEM (widget), TRUE);
#endif
	  gtk_check_menu_item_set_active (GTK_CHECK_MENU_ITEM (widget),
					  NILP (selected_p) ? FALSE : TRUE);
	}
      else
	{
	  invalid_argument_2 ("unknown style", style, descr);
	}

      gtk_widget_set_sensitive (widget, ! NILP (active_p));

      assert (g_signal_connect (G_OBJECT (widget), "activate-item",
                                G_CALLBACK (__generic_button_callback),
                                STORE_LISP_IN_VOID (callback)));
      
      assert (g_signal_connect (G_OBJECT (widget), "activate",
                                G_CALLBACK (__generic_button_callback),
                                STORE_LISP_IN_VOID (callback)));

      /* Now that all the information about the menu item is known, set the
	 remaining properties.
      */
      
      if (main_label)
        {
	  if (NILP (keys))
	    {
	      gtk_container_add (GTK_CONTAINER (widget), main_label);
	    }
	  else
	    {
	      /* Replace the label widget with a hbox containing label and
		 key sequence. */
#ifdef HAVE_GTK2
	      GtkWidget *hbox = gtk_hbox_new (FALSE, 0);
#endif
#ifdef HAVE_GTK3
	      GtkWidget *hbox = gtk_box_new (GTK_ORIENTATION_HORIZONTAL, 0);
#endif
	      GtkWidget *acc = gtk_label_new (LISP_STRING_TO_EXTERNAL (keys,
								       Qutf_8));
	      gtk_widget_set_name (acc, "label");
	      gtk_misc_set_alignment (GTK_MISC (acc), 1.0, 0.5);
	      gtk_container_add (GTK_CONTAINER (hbox), main_label);
	      gtk_container_add (GTK_CONTAINER (hbox), GTK_WIDGET (acc));
	      gtk_container_add (GTK_CONTAINER (widget), hbox);
	    }
	  gtk_misc_set_alignment (GTK_MISC (main_label), 0.0, 0.5);
          
	  if (accel_group && accel_key > 0)
	    gtk_widget_add_accelerator (widget,
					(gchar *)"activate",
					accel_group,
					accel_key,
                                        (GdkModifierType)0,
					GTK_ACCEL_LOCKED);
        }

      return (widget);
    }
  else
    {
      return (NULL);
      /* ABORT (); ???? */
    }
}

static GtkWidget *
menu_descriptor_to_widget (Lisp_Object descr, GtkAccelGroup* accel_group)
{
  GtkWidget *rval = NULL;
  int count = begin_gc_forbidden ();

  /* Cannot GC from here on out... */
  rval = menu_descriptor_to_widget_1 (descr, accel_group);
  unbind_to (count);
  return (rval);
  
}

static gboolean
menu_can_reuse_widget (GtkWidget *child, const Ibyte *label)
{
  /* Everything up at the top level was done using
  ** gtk_xemacs_accel_label_new(), but we still double check to make
  ** sure we don't seriously foobar ourselves.
  */
  gpointer possible_child =
    g_list_nth_data (gtk_container_get_children (GTK_CONTAINER (child)), 0);
  gboolean ret_val = FALSE;

  if (possible_child && GTK_IS_LABEL (possible_child))
    {
      Extbyte *utf_8_label = ITEXT_TO_EXTERNAL (label, Qutf_8);
      Bytecount temp_label_len = strlen (utf_8_label) + 1;
      Extbyte *temp_label = alloca_extbytes (temp_label_len);

      remove_underscores (utf_8_label, &temp_label, temp_label_len);

      if (!strcmp (gtk_label_get_label (GTK_LABEL (possible_child)), temp_label))
        {
          ret_val = TRUE;
        }
    }

  return ret_val;
}

/* Converts a menubar description into a GtkMenuBar... a menubar is a
   list of menus or buttons 
*/
static void
menu_create_menubar (struct frame *f, Lisp_Object descr)
{
#ifdef HAVE_GTK2
  gboolean right_justify = FALSE;
#endif
  Lisp_Object value = descr;
  GtkWidget *menubar = FRAME_GTK_MENUBAR_WIDGET (f);
  GUI_ID id = (GUI_ID) GPOINTER_TO_UINT (g_object_get_qdata (G_OBJECT (menubar), XEMACS_MENU_GUIID_TAG));
  guint menu_position = 0;
  GtkAccelGroup *menubar_accel_group;

  assert (menubar != NULL);

  /* Remove any existing protection for old menu items */
  ungcpro_popup_callbacks (id);

  /* GCPRO the whole damn thing */
  gcpro_popup_callbacks (id, descr);

  menubar_accel_group = gtk_accel_group_new();

  {
    EXTERNAL_LIST_LOOP_2 (item_descr, value)
      {
	GtkWidget *current_child =
	  GTK_WIDGET (g_list_nth_data (gtk_container_get_children (GTK_CONTAINER (menubar)),
				       menu_position));

	if (NILP (item_descr))
	  {
	    /* Need to start right-justifying menus */
#ifdef HAVE_GTK2
	    right_justify = TRUE;
#endif
	    menu_position--;
	  }
	else if (VECTORP (item_descr))
	  {
	    /* It is a button description */
	    GtkWidget *item;

	    item = menu_descriptor_to_widget (item_descr, menubar_accel_group);
	    if (!item)
	      {
		item = gtk_menu_item_new_with_label ("ITEM CREATION ERROR");
	      }

	    gtk_widget_set_name (item, "button");
	    gtk_widget_show_all (item);
#if 0
	    /* The need to check for the parent is an indicator of a
	       possible bug.  Need to ensure we're only deleting the child
	       at only one point in the code. */
	    if (current_child && gtk_widget_get_parent (current_child) != 0)
	      gtk_widget_destroy (current_child);
#endif
	    gtk_menu_shell_insert (GTK_MENU_SHELL (menubar),
                                   item, menu_position);
	  }
	else if (LISTP (item_descr))
	  {
	    /* Need to actually convert it into a menu and slap it in */
	    GtkWidget *widget;

	    /* We may be able to reuse the widget, let's at least check. */
	    if (current_child && menu_can_reuse_widget (current_child,
							XSTRING_DATA (XCAR (item_descr))))
	      {
		widget = menu_convert (item_descr, current_child,
				       menubar_accel_group);
	      }
	    else
	      {
		widget = menu_convert (item_descr, NULL, menubar_accel_group);
		if (current_child && gtk_widget_get_parent (current_child) != 0)
		  {
                    gtk_container_remove (GTK_CONTAINER (menubar),
                                          current_child);
		  }
		gtk_menu_shell_insert (GTK_MENU_SHELL (menubar),
                                       widget, menu_position);
	      }

	    if (widget)
	      {
#ifdef HAVE_GTK2
		if (right_justify)
                  gtk_menu_item_right_justify (GTK_MENU_ITEM (widget));
#endif
	      }
	    else
	      {
		widget = gtk_menu_item_new_with_label ("ERROR");
		/* ABORT() */
	      }
	    gtk_widget_show_all (widget);
	  }
	else if (STRINGP (item_descr))
	  {
	    /* Do I really want to be this careful?  Anything else in a
	       menubar description is illegal */
	  }
	menu_position++;
      }
  }

  /* Need to delete any menu items that were past the bounds of the new one */
  {
    GList *l = NULL;

    while ((l = g_list_nth (gtk_container_get_children (GTK_CONTAINER (menubar)),
			    menu_position)))
      {
	gpointer data = l->data;
	l = g_list_remove_link (gtk_container_get_children (GTK_CONTAINER (menubar)),
				l);

	if (data)
	  {
	    gtk_widget_destroy (GTK_WIDGET (data));
	  }
      }
  }

  /* Attach the new accelerator group to the frame. */
  gtk_window_add_accel_group (GTK_WINDOW (FRAME_GTK_SHELL_WIDGET(f)),
			      menubar_accel_group);
}


/* Deal with getting/setting the menubar */

#ifdef HAVE_GTK2
static gboolean
run_menubar_hook (GtkWidget *widget, GdkEventButton *UNUSED (event),
		  gpointer UNUSED (user_data))
{
  if (!GTK_MENU_SHELL(widget)->active)
    {
      run_hook_trapping_problems (Qmenubar, Qactivate_menubar_hook,
				  INHIBIT_EXISTING_PERMANENT_DISPLAY_OBJECT_DELETION);
    }
  return FALSE;
}
#endif

#ifdef HAVE_GTK3
static gboolean
run_menubar_hook (GtkWidget *widget, GdkEventButton *event,
		  gpointer UNUSED (user_data))
{
  /* Do we have to be worried about being active here like GTK 2? */
  run_hook_trapping_problems (Qmenubar, Qactivate_menubar_hook,
			      INHIBIT_EXISTING_PERMANENT_DISPLAY_OBJECT_DELETION);
  if (event && event->type == GDK_BUTTON_PRESS)
    populate_menubar_item_for_event (widget, event);
  return FALSE;
}

/* When the menubar is deactivated (a menu was closed) forget the
   prepopulation marks:  the next activation must populate again. */
static void
menubar_deactivate_hook (GtkWidget *menubar, gpointer UNUSED (user_data))
{
  GList *children = gtk_container_get_children (GTK_CONTAINER (menubar));
  GList *l;

  for (l = children; l; l = l->next)
    g_object_set_qdata (G_OBJECT (l->data), XEMACS_MENU_PREPOPULATED_TAG, NULL);
  g_list_free (children);
}

/* F10 activates the menubar's first item; fill that submenu in before
   GTK's window class handler selects the item and maps its popup.  A
   user handler on the window runs before the window's class closure
   when the key event has propagated up from the focused widget. */
static gboolean
menubar_window_key_hook (GtkWidget *UNUSED (window), GdkEventKey *event,
                         gpointer user_data)
{
  GtkWidget *menubar = GTK_WIDGET (user_data);

  if (event && event->keyval == GDK_KEY_F10)
    {
      GList *children = gtk_container_get_children (GTK_CONTAINER (menubar));
      if (children)
        populate_menubar_item (GTK_WIDGET (children->data));
      g_list_free (children);
    }
  return FALSE;
}
#endif

static void
create_menubar_widget (struct frame *f)
{
  GUI_ID id = new_gui_id ();
  GtkWidget *menubar = gtk_xemacs_menubar_new (f);
  gtk_widget_set_name (menubar, "menubar");

  gtk_box_pack_start (GTK_BOX (FRAME_GTK_CONTAINER_WIDGET (f)), menubar, FALSE, FALSE, 0);

  assert (g_signal_connect (G_OBJECT (menubar), "button-press-event",
                            G_CALLBACK (run_menubar_hook), NULL));
#ifdef HAVE_GTK3
  assert (g_signal_connect (G_OBJECT (menubar), "deactivate",
                            G_CALLBACK (menubar_deactivate_hook), NULL));
  assert (g_signal_connect (G_OBJECT (menubar), "enter-notify-event",
                            G_CALLBACK (menubar_enter_notify_hook), NULL));
  assert (g_signal_connect (G_OBJECT (FRAME_GTK_SHELL_WIDGET (f)),
                            "key-press-event",
                            G_CALLBACK (menubar_window_key_hook), menubar));
#endif

  FRAME_GTK_MENUBAR_WIDGET (f) = menubar;
  g_object_set_qdata (G_OBJECT (menubar), XEMACS_MENU_GUIID_TAG, GUINT_TO_POINTER (id));
  g_object_weak_ref (G_OBJECT (menubar), __remove_gcpro_by_id, GUINT_TO_POINTER (id));
}

static int
set_frame_menubar (struct frame *f, int first_time_p)
{
  Lisp_Object menubar;
  struct gcpro gcpro1;
  int menubar_visible;
  /* As for the toolbar, the minibuffer does not have its own menubar. */
  struct window *w = XWINDOW (FRAME_LAST_NONMINIBUF_WINDOW (f));

  if (! FRAME_GTK_P (f))
    return 0;

  /***** first compute the contents of the menubar *****/

  if (! first_time_p)
    {
      /* evaluate `current-menubar' in the buffer of the selected window
	 of the frame in question. */
      menubar = symbol_value_in_buffer (Qcurrent_menubar, w->buffer);
    }
  else
    {
      /* That's a little tricky the first time since the frame isn't
	 fully initialized yet. */
      menubar = Fsymbol_value (Qcurrent_menubar);
    }

  if (NILP (menubar))
    {
      menubar = Vblank_menubar;
      menubar_visible = 0;
    }
  else
    {
      menubar_visible = !NILP (w->menubar_visible_p);
    }

  GCPRO1 (menubar);

  if (!FRAME_GTK_MENUBAR_WIDGET (f))
    {
      create_menubar_widget (f);
    }

  /* Populate the menubar, but nothing is shown yet.  Rebuilding the
     menubar destroys and re-inserts its widgets, and GTK complains
     about the zero-sized damage regions that unmapping them produces,
     so only do it when the description actually changed or has never
     been built:  the buffer may have changed (or the menubar may have
     been marked dirty) while `current-menubar' still describes the
     same menu, and that churn is what we are avoiding here.  A nil
     cache is the first build and must populate; comparing descriptions
     covers a buffer change, since that only matters through the menu
     the changed buffer describes.  */
  if (NILP (FRAME_GTK_MENUBAR_DATA (f))
      || NILP (Fequal (XFRAME_GTK_MENUBAR_DATA_UPTODATE (f), menubar)))
    {
      Lisp_Object old_buffer;
      int count = specpdl_depth ();

      old_buffer = Fcurrent_buffer ();
      record_unwind_protect (Fset_buffer, old_buffer);
      Fset_buffer (XWINDOW (FRAME_SELECTED_WINDOW (f))->buffer);

      menu_create_menubar (f, menubar);

      Fset_buffer (old_buffer);
      unbind_to (count);
    }

  FRAME_GTK_MENUBAR_DATA (f) =
    Fcons (XWINDOW (FRAME_LAST_NONMINIBUF_WINDOW (f))->buffer, menubar);

  UNGCPRO;

  return (menubar_visible);
}

/* Called from gtk_create_widgets() to create the initial menubar of a frame
   before it is mapped, so that the window is mapped with the menubar already
   there instead of us tacking it on later and thrashing the window after it
   is visible. */
int
gtk_initialize_frame_menubar (struct frame *f)
{
  create_menubar_widget  (f);
  return set_frame_menubar (f, 1);
}


static void
gtk_update_frame_menubar_internal (struct frame *f)
{
  /* We assume the menubar contents has changed if the global flag is set,
     or if the current buffer has changed, or if the menubar has never
     been updated before.
   */
  int menubar_contents_changed =
    (f->menubar_changed
     || NILP (FRAME_GTK_MENUBAR_DATA (f))
     || (!EQ (XFRAME_GTK_MENUBAR_DATA_LASTBUFF (f),
	      XWINDOW (FRAME_LAST_NONMINIBUF_WINDOW (f))->buffer)));

  gboolean menubar_was_visible = gtk_widget_get_visible (FRAME_GTK_MENUBAR_WIDGET (f));
  gboolean menubar_will_be_visible = menubar_was_visible;
  gboolean menubar_visibility_changed;

  if (menubar_contents_changed)
    {
      menubar_will_be_visible = set_frame_menubar (f, 0);
    }

  menubar_visibility_changed = menubar_was_visible != menubar_will_be_visible;

  if (!menubar_visibility_changed)
    {
      return;
    }

  /* We hide and show the menubar's parent (which is actually the
     GtkHandleBox)... this is to simplify the code that destroys old
     menu items, etc.  There is no easy way to get the child out of a
     handle box, and I didn't want to add yet another stupid widget
     slot to struct gtk_frame. */
  if (menubar_will_be_visible)
    {
      gtk_widget_show_all (gtk_widget_get_parent (FRAME_GTK_MENUBAR_WIDGET (f)));
    }
  else
    {
      gtk_widget_hide (gtk_widget_get_parent (FRAME_GTK_MENUBAR_WIDGET (f)));
    }

  MARK_FRAME_SIZE_SLIPPED (f);
}

static void
gtk_update_frame_menubars (struct frame *f)
{
#ifdef HAVE_GTK2
  GtkWidget *menubar = NULL;
#endif

  assert (FRAME_GTK_P (f));

#ifdef HAVE_GTK2
  menubar = FRAME_GTK_MENUBAR_WIDGET (f);

  if ((GTK_MENU_SHELL (menubar)->active) ||
      (GTK_MENU_SHELL (menubar)->have_grab) ||
      (GTK_MENU_SHELL (menubar)->have_xgrab))
    {
      return;
    }
#endif

  gtk_update_frame_menubar_internal (f);
}

static void
gtk_free_frame_menubars (struct frame *f)
{
  GtkWidget *menubar_widget;

  assert (FRAME_GTK_P (f));

  menubar_widget = FRAME_GTK_MENUBAR_WIDGET (f);
  if (menubar_widget)
    {
      gtk_widget_destroy (menubar_widget);
    }
}

static void 
popdown_menu_cb (GtkMenuShell *UNUSED (menu), gpointer UNUSED (user_data))
{
  popup_up_p--;
}

static void
gtk_popup_menu (Lisp_Object menu_desc, Lisp_Object event)
{
  struct Lisp_Event *eev = NULL;
  GtkWidget *widget = NULL;
  GtkWidget *menu = NULL;
  gpointer id = NULL;

  /* Do basic error checking first... */
  if (SYMBOLP (menu_desc))
    menu_desc = Fsymbol_value (menu_desc);
  CHECK_CONS (menu_desc);
  CHECK_STRING (XCAR (menu_desc));

  /* Now lets get down to business... */
  widget = menu_descriptor_to_widget (menu_desc, NULL);
  menu = gtk_menu_item_get_submenu (GTK_MENU_ITEM (widget));
  gtk_widget_set_name (widget, "popupmenu");
  id = g_object_get_qdata (G_OBJECT (widget), XEMACS_MENU_GUIID_TAG);

  __activate_menu (GTK_MENU_ITEM (widget), id);

  if (!NILP (event))
    {
      CHECK_LIVE_EVENT (event);
      eev = XEVENT (event);

      if ((eev->event_type != button_press_event) &&
	  (eev->event_type != button_release_event))
	wrong_type_argument (Qmouse_event_p, event);
    }
  else if (!NILP (Vthis_command_keys))
    {
      /* If an event wasn't passed, use the last event of the event
         sequence currently being executed, if that event is a mouse
         event. */
      eev = XEVENT (Vthis_command_keys);
      if ((eev->event_type != button_press_event) &&
	  (eev->event_type != button_release_event))
	eev = NULL;
    }

  gtk_widget_show (menu);

  popup_up_p++;
  assert (g_signal_connect (G_OBJECT (menu), "deactivate",
                            G_CALLBACK (popdown_menu_cb), NULL));
		      
  gtk_menu_popup (GTK_MENU (menu), NULL, NULL, NULL, NULL,
                  eev ? EVENT_BUTTON_BUTTON (eev) : 0,
                  eev ? eev->timestamp : GDK_CURRENT_TIME);
}

DEFUN ("gtk-build-xemacs-menu", Fgtk_build_xemacs_menu, 1, 1, 0, /*
Returns a GTK menu item from MENU, a standard XEmacs menu description.
See the definition of `popup-menu' for more information on the format of MENU.
*/
       (menu))
{
  GtkWidget *w = menu_descriptor_to_widget (menu, NULL);

  return (w ? build_gtk_object (G_OBJECT (w)) : Qnil);
}


void
syms_of_menubar_gtk (void)
{
  DEFSUBR (Fgtk_build_xemacs_menu);
}

void
console_type_create_menubar_gtk (void)
{
  CONSOLE_HAS_METHOD (gtk, update_frame_menubars);
  CONSOLE_HAS_METHOD (gtk, free_frame_menubars);
  CONSOLE_HAS_METHOD (gtk, popup_menu);
}

void
vars_of_menubar_gtk (void)
{
  Fprovide (intern ("gtk-menubars"));
}

/*---------------------------------------------------------------------------*/

