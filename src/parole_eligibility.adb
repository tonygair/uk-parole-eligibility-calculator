package body Parole_Eligibility
  with SPARK_Mode => On
is

  function Parole_Eligibility_Day (Sentence_Start : Sentence_Start_Day; Sentence_Length : Sentence_Days) return Day_Number
  is
  begin
    return Day_Number(Sentence_Start) + Day_Number(Sentence_Length * Custodial_Fraction_Numerator / Custodial_Fraction_Denominator);
  end Parole_Eligibility_Day;

  procedure Decide
    (MoJ : in MoJ_Record;
     HMPPS : in HMPPS_Record;
     Probation : in Probation_Record;
     Parole_Board : in Parole_Board_Record;
     Citizen : in Citizen_Record;
     Context : in Query_Context;
     Days_Until_Parole : out Days_Counter;
     Reason : out Decision_Reason)
  is
    Parole_Eligibility_Date : Day_Number;
  begin
    if not Records_Agree (MoJ, HMPPS, Probation, Parole_Board, Citizen) then
      Reason := Records_Disagree;
      Days_Until_Parole := 0;
    elsif MoJ.Sentence_Length_Days < Min_EDS_Sentence_Days or MoJ.Sentence_Length_Days > Max_EDS_Sentence_Days then
      Reason := Sentence_Out_Of_EDS_Range;
      Days_Until_Parole := 0;
    elsif MoJ.Offence /= Standard then
      Reason := Excluded_Offence;
      Days_Until_Parole := 0;
    elsif HMPPS.Recall_Active then
      Reason := Recall_Active;
      Days_Until_Parole := 0;
    else
      Parole_Eligibility_Date := Parole_Eligibility_Day (MoJ.Sentence_Start, MoJ.Sentence_Length_Days);
      if Context.As_Of_Date < Parole_Eligibility_Date - Day_Number (Parole_Window_Days) then
        Reason := Pre_Parole_Window;
        Days_Until_Parole := 0;
      elsif not Parole_Board.Risk_Assessment_Passed or not Probation.Approved_Address_Available then
        Reason := Risk_Or_Probation_Failed;
        Days_Until_Parole := 0;
      else
        Reason := Eligible_For_Parole_Board_Referral;
        Days_Until_Parole := 0;
      end if;
    end if;
  end Decide;

end Parole_Eligibility;
