--  parole_eligibility_gui.adb
--  ============================================================================
--  Gnoga front-end for the UK Parole Board referral-eligibility calculator.
--
--  Chapter 4 of The Dark Factory's civic-software series. The SPARK-verified
--  core (Parole_Eligibility.Decide) is called directly from the GUI handler —
--  single-stack Ada, no FFI, no JSON, no IPC.
--
--  This is a DEMONSTRATOR, not a production HMPPS / Parole Board tool. The
--  verified core models the statutory referral-eligibility gates only
--  (sentence length 4..25 yrs, non-excluded offence, no active recall,
--  within 26-week parole window, Parole Board risk assessment passed,
--  approved address available). It does NOT model the Parole Board's actual
--  release decision, oral hearings, victim-notification timing, or any of
--  the case-management workflow that surrounds an actual Parole referral.
--  ============================================================================

with Ada.Exceptions;
with Ada.Calendar;
with Ada.Calendar.Arithmetic;

with UXStrings;

with Gnoga;
with Gnoga.Application.Multi_Connect;
with Gnoga.Gui.Base;
with Gnoga.Gui.Element.Common;
with Gnoga.Gui.Element.Form;
with Gnoga.Types;
with Gnoga.Gui.View;
with Gnoga.Gui.Window;

with Parole_Eligibility;

procedure Parole_Eligibility_Gui is
   use Gnoga;
   use all type Gnoga.String;

   Disclaimer_Banner : constant Gnoga.String :=
     "DEMONSTRATOR ONLY. Models the statutory referral-eligibility gates "
     & "for Extended Determinate Sentence (EDS) subjects (sentence length "
     & "4..25 years, non-excluded offence, no active recall, within "
     & "26-week Parole window, Parole Board risk assessment passed, "
     & "approved address available). Does NOT model the Parole Board's "
     & "actual release decision, oral hearings, victim notification, or "
     & "any surrounding case-management workflow. NOT for use in real "
     & "Parole referral decisions.";

   --------------------------------------------------------------------
   --  Calendar helpers — GUI-layer only (NOT in the SPARK core).
   --
   --  Epoch is 1901-01-01.  Day_Number is range 0 .. 100_000.
   --------------------------------------------------------------------

   function Days_Since_Epoch (Date_Str : Standard.String) return Integer is
      use Ada.Calendar;
      use Ada.Calendar.Arithmetic;
      Epoch : constant Time := Time_Of (1901, 1, 1);
      T     : constant Time := Time_Of
        (Year   => Year_Number   (Integer'Value (Date_Str (Date_Str'First     .. Date_Str'First + 3))),
         Month  => Month_Number  (Integer'Value (Date_Str (Date_Str'First + 5 .. Date_Str'First + 6))),
         Day    => Day_Number    (Integer'Value (Date_Str (Date_Str'First + 8 .. Date_Str'First + 9))));
      Days  : Day_Count;
      Secs  : Duration;
      Lps   : Leap_Seconds_Count;
   begin
      Difference (T, Epoch, Days, Secs, Lps);
      return Integer (Days);
   end Days_Since_Epoch;

   --------------------------------------------------------------------
   --  Per-connection state.
   --------------------------------------------------------------------

   type App_Info is new Gnoga.Types.Connection_Data_Type with record
      Window     : Gnoga.Gui.Window.Pointer_To_Window_Class;
      View       : Gnoga.Gui.View.View_Type;

      Banner     : Gnoga.Gui.Element.Common.DIV_Type;
      Title      : Gnoga.Gui.Element.Common.DIV_Type;

      Form       : Gnoga.Gui.Element.Form.Form_Type;

      MoJ_Sub_L     : Gnoga.Gui.Element.Form.Label_Type;
      MoJ_Sub       : Gnoga.Gui.Element.Form.Number_Type;

      HMPPS_Sub_L   : Gnoga.Gui.Element.Form.Label_Type;
      HMPPS_Sub     : Gnoga.Gui.Element.Form.Number_Type;

      Prob_Sub_L    : Gnoga.Gui.Element.Form.Label_Type;
      Prob_Sub      : Gnoga.Gui.Element.Form.Number_Type;

      PB_Sub_L      : Gnoga.Gui.Element.Form.Label_Type;
      PB_Sub        : Gnoga.Gui.Element.Form.Number_Type;

      Citi_Sub_L    : Gnoga.Gui.Element.Form.Label_Type;
      Citi_Sub      : Gnoga.Gui.Element.Form.Number_Type;

      Sent_Start_L  : Gnoga.Gui.Element.Form.Label_Type;
      Sent_Start    : Gnoga.Gui.Element.Form.Date_Type;

      Sent_Len_L    : Gnoga.Gui.Element.Form.Label_Type;
      Sent_Len      : Gnoga.Gui.Element.Form.Number_Type;

      Offence_L     : Gnoga.Gui.Element.Form.Label_Type;
      Offence       : Gnoga.Gui.Element.Form.Selection_Type;

      Recall_L      : Gnoga.Gui.Element.Form.Label_Type;
      Recall        : Gnoga.Gui.Element.Form.Check_Box_Type;

      Addr_L        : Gnoga.Gui.Element.Form.Label_Type;
      Addr          : Gnoga.Gui.Element.Form.Check_Box_Type;

      Risk_L        : Gnoga.Gui.Element.Form.Label_Type;
      Risk          : Gnoga.Gui.Element.Form.Check_Box_Type;

      As_Of_L       : Gnoga.Gui.Element.Form.Label_Type;
      As_Of         : Gnoga.Gui.Element.Form.Date_Type;

      Result_Reason : Gnoga.Gui.Element.Common.DIV_Type;
      Result_Days   : Gnoga.Gui.Element.Common.DIV_Type;
      Result_Window : Gnoga.Gui.Element.Common.DIV_Type;

      Footer        : Gnoga.Gui.Element.Common.DIV_Type;

      Calculate     : Gnoga.Gui.Element.Form.Submit_Button_Type;
   end record;

   type App_Ptr is access all App_Info;

   --------------------------------------------------------------------
   --  Selection_Type → Offence_Class. Fully-qualified literals avoid
   --  the Ada predefined-Standard-package collision under
   --  `use Parole_Eligibility;`.
   --------------------------------------------------------------------

   function Selected_Offence_Class
     (Sel : in out Gnoga.Gui.Element.Form.Selection_Type)
      return Parole_Eligibility.Offence_Class
   is
      V : constant Standard.String := UXStrings.To_UTF_8 (Sel.Value);
   begin
      if V = "Standard" then
         return Parole_Eligibility.Standard;
      elsif V = "Sexual_Offence" then
         return Parole_Eligibility.Sexual_Offence;
      elsif V = "Terror_Offence" then
         return Parole_Eligibility.Terror_Offence;
      elsif V = "Life_Mandatory" then
         return Parole_Eligibility.Life_Mandatory;
      else
         return Parole_Eligibility.Standard;
      end if;
   end Selected_Offence_Class;

   --------------------------------------------------------------------
   --  Calculate handler — calls into the SPARK core.
   --------------------------------------------------------------------

   procedure On_Calculate (Object : in out Gnoga.Gui.Base.Base_Type'Class) is
      App : constant App_Ptr := App_Ptr (Object.Connection_Data);
      use Parole_Eligibility;

      MoJ_Sub_I    : constant Integer := Value (App.MoJ_Sub.Value);
      HMPPS_Sub_I  : constant Integer := Value (App.HMPPS_Sub.Value);
      Prob_Sub_I   : constant Integer := Value (App.Prob_Sub.Value);
      PB_Sub_I     : constant Integer := Value (App.PB_Sub.Value);
      Citi_Sub_I   : constant Integer := Value (App.Citi_Sub.Value);
      Sent_Start_I : constant Integer :=
        Days_Since_Epoch (UXStrings.To_UTF_8 (App.Sent_Start.Value));
      Sent_Len_I   : constant Integer := Value (App.Sent_Len.Value);
      Offence_V    : constant Offence_Class :=
        Selected_Offence_Class (App.Offence);
      Recall_V     : constant Boolean := App.Recall.Checked;
      Addr_V       : constant Boolean := App.Addr.Checked;
      Risk_V       : constant Boolean := App.Risk.Checked;
      As_Of_I      : constant Integer :=
        Days_Since_Epoch (UXStrings.To_UTF_8 (App.As_Of.Value));

      MoJ_R    : MoJ_Record;
      HMPPS_R  : HMPPS_Record;
      Prob_R   : Probation_Record;
      PB_R     : Parole_Board_Record;
      Citi_R   : Citizen_Record;
      Ctx      : Query_Context;
      Days_Out : Days_Counter;
      Reason   : Decision_Reason;
   begin
      MoJ_R := (Subject              => MoJ_Subject_Id (Natural (MoJ_Sub_I)),
                Sentence_Start       => Sentence_Start_Day (Sent_Start_I),
                Sentence_Length_Days => Sentence_Days (Sent_Len_I),
                Offence              => Offence_V);

      HMPPS_R := (Subject        => HMPPS_Subject_Id (Natural (HMPPS_Sub_I)),
                  Sentence_Start => Sentence_Start_Day (Sent_Start_I),
                  Recall_Active  => Recall_V);

      Prob_R := (Subject                    => Probation_Subject_Id (Natural (Prob_Sub_I)),
                 Approved_Address_Available => Addr_V);

      PB_R := (Subject               => Parole_Board_Subject_Id (Natural (PB_Sub_I)),
               Risk_Assessment_Passed => Risk_V);

      Citi_R := (Subject => Citizen_Subject_Id (Natural (Citi_Sub_I)));

      Ctx := (As_Of_Date => Day_Number (As_Of_I));

      Decide (MoJ_R, HMPPS_R, Prob_R, PB_R, Citi_R, Ctx, Days_Out, Reason);

      App.Result_Reason.Inner_HTML
        ("<strong>" & From_UTF_8 (Decision_Reason'Image (Reason)) & "</strong>");

      App.Result_Days.Inner_HTML
        ("Days until Parole referral: <strong>"
         & Image (Integer (Days_Out)) & "</strong>");

      --  Compute and show the Parole window so the operator can sanity-
      --  check Pre_Parole_Window / Eligible decisions.
      declare
         PED : constant Day_Number :=
           Parole_Eligibility_Day (MoJ_R.Sentence_Start,
                                   MoJ_R.Sentence_Length_Days);
      begin
         App.Result_Window.Inner_HTML
           ("Parole Eligibility Day = "  & Image (Integer (PED))
            & " (epoch 1901-01-01) — 26-week window opens at day "
            & Image (Integer (PED) - Parole_Window_Days)
            & ".");
      end;
   exception
      when E : others =>
         App.Result_Reason.Inner_HTML
           ("ERROR: " & From_UTF_8 (Ada.Exceptions.Exception_Message (E)));
         App.Result_Days.Inner_HTML   ("");
         App.Result_Window.Inner_HTML ("");
   end On_Calculate;

   --------------------------------------------------------------------
   --  Connection setup.
   --------------------------------------------------------------------

   procedure On_Connect
     (Main_Window : in out Gnoga.Gui.Window.Window_Type'Class;
      Connection  :    access Gnoga.Application.Multi_Connect.Connection_Holder_Type)
   is
      pragma Unreferenced (Connection);
      App : constant App_Ptr := new App_Info;
   begin
      Main_Window.Connection_Data (Data => App);
      App.Window := Main_Window'Unchecked_Access;

      App.View.Create (Parent => Main_Window);
      App.View.Box_Width (Value => 760);

      App.Banner.Create  (Parent => App.View, Content => Disclaimer_Banner);
      App.Banner.Background_Color ("#fff3cd");
      App.Banner.Color  ("#664d03");

      App.Title.Create (Parent => App.View,
                        Content =>
                          "<h2>UK Parole Board referral eligibility calculator</h2>"
                          & "<p>Formally-verified Ada/SPARK 2014 demonstrator. "
                          & "<a href=""https://github.com/tonygair/uk-parole-eligibility-calculator"" target=""_blank"">"
                          & "Source &amp; proof on GitHub.</a></p>");

      App.Form.Create (Parent => App.View);

      App.MoJ_Sub.Create (Form => App.Form);
      App.MoJ_Sub.Value (12345);
      App.MoJ_Sub_L.Create (Form => App.Form, Label_For => App.MoJ_Sub,
                            Content => "MoJ subject ID: ");
      App.Form.New_Line;

      App.HMPPS_Sub.Create (Form => App.Form);
      App.HMPPS_Sub.Value (12345);
      App.HMPPS_Sub_L.Create (Form => App.Form, Label_For => App.HMPPS_Sub,
                              Content => "HMPPS subject ID: ");
      App.Form.New_Line;

      App.Prob_Sub.Create (Form => App.Form);
      App.Prob_Sub.Value (12345);
      App.Prob_Sub_L.Create (Form => App.Form, Label_For => App.Prob_Sub,
                             Content => "Probation subject ID: ");
      App.Form.New_Line;

      App.PB_Sub.Create (Form => App.Form);
      App.PB_Sub.Value (12345);
      App.PB_Sub_L.Create (Form => App.Form, Label_For => App.PB_Sub,
                           Content => "Parole Board subject ID: ");
      App.Form.New_Line;

      App.Citi_Sub.Create (Form => App.Form);
      App.Citi_Sub.Value (12345);
      App.Citi_Sub_L.Create (Form => App.Form, Label_For => App.Citi_Sub,
                             Content => "Citizen subject ID: ");
      App.Form.New_Line;

      App.Sent_Start.Create (Form => App.Form);
      App.Sent_Start.Value ("2023-02-14");
      App.Sent_Start_L.Create (Form => App.Form, Label_For => App.Sent_Start,
                               Content => "Sentence start date: ");
      App.Form.New_Line;

      App.Sent_Len.Create (Form => App.Form);
      App.Sent_Len.Value (2555);
      App.Sent_Len_L.Create (Form => App.Form, Label_For => App.Sent_Len,
                             Content => "Sentence length (days, 1460..9125 = 4..25 yrs): ");
      App.Form.New_Line;

      App.Offence.Create (Form => App.Form);
      App.Offence.Add_Option (Value => "Standard",       Text => "Standard");
      App.Offence.Add_Option (Value => "Sexual_Offence", Text => "Sexual offence (excluded)");
      App.Offence.Add_Option (Value => "Terror_Offence", Text => "Terror offence (excluded, CTSA 2021)");
      App.Offence.Add_Option (Value => "Life_Mandatory", Text => "Life mandatory (excluded)");
      App.Offence_L.Create (Form => App.Form, Label_For => App.Offence,
                            Content => "Offence class: ");
      App.Form.New_Line;

      App.Recall.Create (Form => App.Form);
      App.Recall.Checked (False);
      App.Recall_L.Create (Form => App.Form, Label_For => App.Recall,
                           Content => "Recall active? ");
      App.Form.New_Line;

      App.Addr.Create (Form => App.Form);
      App.Addr.Checked (True);
      App.Addr_L.Create (Form => App.Form, Label_For => App.Addr,
                         Content => "Probation approved address available? ");
      App.Form.New_Line;

      App.Risk.Create (Form => App.Form);
      App.Risk.Checked (True);
      App.Risk_L.Create (Form => App.Form, Label_For => App.Risk,
                         Content => "Parole Board risk assessment passed? ");
      App.Form.New_Line;

      App.As_Of.Create (Form => App.Form);
      App.As_Of.Value ("2027-08-15");
      App.As_Of_L.Create (Form => App.Form, Label_For => App.As_Of,
                          Content => "As-of date: ");
      App.Form.New_Line;
      App.Form.New_Line;

      App.Calculate.Create (Form => App.Form, Value => "Decide");
      App.Form.On_Submit_Handler (Handler => On_Calculate'Unrestricted_Access);
      App.Form.New_Line;
      App.Form.New_Line;

      App.Result_Reason.Create (Parent => App.View, Content => "(awaiting input)");
      App.Result_Days.Create   (Parent => App.View, Content => "");
      App.Result_Window.Create (Parent => App.View, Content => "");

      App.Footer.Create
        (Parent  => App.View,
         Content =>
           "<hr style=""margin-top:2em""/>"
           & "<p><small><em>Worked demonstrator by "
           & "<strong>The Dark Factory Ltd</strong>, South Shields. "
           & "Chapter 4 of our civic software series — "
           & "Chapter 1: <a href=""https://hmpps-release-demo.thedarkfactory.dev/"" target=""_blank"">"
           & "HMPPS sentence-release calculator</a>; "
           & "Chapter 2: <a href=""https://state-pension-demo.thedarkfactory.dev/"" target=""_blank"">"
           & "UK State Pension calculator</a>; "
           & "Chapter 3: <a href=""https://hdc-demo.thedarkfactory.dev/"" target=""_blank"">"
           & "Home Detention Curfew eligibility calculator</a>. "
           & "Machine-produced via The Dark Factory's Ada/SPARK forge pipeline "
           & "(Kevin amygdala-shaped body-fill + three-probe gate: "
           & "<code>gnatmake -gnatc</code>, <code>gnatprove --level=0</code>, "
           & "component-tier behavioural test). End-to-end factory build: "
           & "67 seconds wall-clock. "
           & "To commission a production version, or apply the same "
           & "formally-verified approach to other civilian government "
           & "calculators, contact "
           & "<a href=""mailto:tony.gair@thedarkfactory.co.uk"">"
           & "tony.gair@thedarkfactory.co.uk</a>.</em></small></p>");
   exception
      when E : others =>
         Gnoga.Log (Message => "On_Connect: ", Occurrence => E);
   end On_Connect;

begin
   Gnoga.Application.Title (Name =>
     "UK Parole Board Referral Eligibility — Demonstrator");
   Gnoga.Application.HTML_On_Close
     (HTML => "Demonstrator closed.");
   Gnoga.Application.Multi_Connect.Initialize (Port => 8093);
   Gnoga.Application.Multi_Connect.On_Connect_Handler
     (Event => On_Connect'Unrestricted_Access);
   Gnoga.Application.Multi_Connect.Message_Loop;
exception
   when E : others =>
      Gnoga.Log (E);
end Parole_Eligibility_Gui;
