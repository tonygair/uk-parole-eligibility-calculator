-- Copyright (C) 2024 The Dark Factory Ltd
-- SPDX-License-Identifier: Apache-2.0

package Parole_Eligibility with SPARK_Mode => On is

  type MoJ_Subject_Id          is new Natural;
  type HMPPS_Subject_Id        is new Natural;
  type Probation_Subject_Id    is new Natural;
  type Parole_Board_Subject_Id is new Natural;
  type Citizen_Subject_Id      is new Natural;

  type Day_Number is range 0 .. 100_000;  -- days from 1901-01-01
  subtype Sentence_Start_Day is Day_Number range 36_525 .. 65_000;
  subtype Sentence_Days is Integer range 0 .. 18_250;  -- 0 to 50 years (wider than EDS-meaningful 4..25 yr band so the range gate fires at runtime)
  Min_EDS_Sentence_Days : constant Sentence_Days := 1_460;  -- 4 years
  Max_EDS_Sentence_Days : constant Sentence_Days := 9_125;  -- 25 years
  Custodial_Fraction_Numerator   : constant Natural := 2;
  Custodial_Fraction_Denominator : constant Natural := 3;
  Parole_Window_Days : constant Natural := 182;  -- 26 weeks

  type Offence_Class is (Standard, Sexual_Offence, Terror_Offence, Life_Mandatory);

  type MoJ_Record is record
    Subject : MoJ_Subject_Id;
    Sentence_Start : Sentence_Start_Day;
    Sentence_Length_Days : Sentence_Days;
    Offence : Offence_Class;
  end record;

  type HMPPS_Record is record
    Subject : HMPPS_Subject_Id;
    Sentence_Start : Sentence_Start_Day;
    Recall_Active : Boolean;
  end record;

  type Probation_Record is record
    Subject : Probation_Subject_Id;
    Approved_Address_Available : Boolean;
  end record;

  type Parole_Board_Record is record
    Subject : Parole_Board_Subject_Id;
    Risk_Assessment_Passed : Boolean;
  end record;

  type Citizen_Record is record
    Subject : Citizen_Subject_Id;
  end record;

  type Query_Context is record
    As_Of_Date : Day_Number;
  end record;

  function Records_Agree (MoJ : MoJ_Record; HMPPS : HMPPS_Record; Probation : Probation_Record; Parole_Board : Parole_Board_Record; Citizen : Citizen_Record) return Boolean is
    (Natural(MoJ.Subject) = Natural(HMPPS.Subject)
     and then Natural(HMPPS.Subject) = Natural(Probation.Subject)
     and then Natural(Probation.Subject) = Natural(Parole_Board.Subject)
     and then Natural(Parole_Board.Subject) = Natural(Citizen.Subject)
     and then MoJ.Sentence_Start = HMPPS.Sentence_Start);

  function Parole_Eligibility_Day (Sentence_Start : Sentence_Start_Day; Sentence_Length : Sentence_Days) return Day_Number
    with Post => Parole_Eligibility_Day'Result = Day_Number(Sentence_Start) + Day_Number(Sentence_Length * Custodial_Fraction_Numerator / Custodial_Fraction_Denominator);

  type Decision_Reason is
    (Records_Disagree,
     Sentence_Out_Of_EDS_Range,
     Excluded_Offence,
     Recall_Active,
     Pre_Parole_Window,
     Risk_Or_Probation_Failed,
     Eligible_For_Parole_Board_Referral);

  subtype Days_Counter is Integer range 0 .. 100_000;

  procedure Decide
    (MoJ : in MoJ_Record;
     HMPPS : in HMPPS_Record;
     Probation : in Probation_Record;
     Parole_Board : in Parole_Board_Record;
     Citizen : in Citizen_Record;
     Context : in Query_Context;
     Days_Until_Parole : out Days_Counter;
     Reason : out Decision_Reason)
    with Post =>
      (if Reason = Records_Disagree then
         Days_Until_Parole = 0
         and not Records_Agree(MoJ, HMPPS, Probation, Parole_Board, Citizen))
      and then
      (if Reason = Sentence_Out_Of_EDS_Range then
         Days_Until_Parole = 0
         and Records_Agree(MoJ, HMPPS, Probation, Parole_Board, Citizen)
         and (MoJ.Sentence_Length_Days < Min_EDS_Sentence_Days or MoJ.Sentence_Length_Days > Max_EDS_Sentence_Days))
      and then
      (if Reason = Excluded_Offence then
         Days_Until_Parole = 0
         and Records_Agree(MoJ, HMPPS, Probation, Parole_Board, Citizen)
         and MoJ.Sentence_Length_Days >= Min_EDS_Sentence_Days
         and MoJ.Sentence_Length_Days <= Max_EDS_Sentence_Days
         and MoJ.Offence /= Standard)
      and then
      (if Reason = Recall_Active then
         Days_Until_Parole = 0
         and Records_Agree(MoJ, HMPPS, Probation, Parole_Board, Citizen)
         and MoJ.Sentence_Length_Days >= Min_EDS_Sentence_Days
         and MoJ.Sentence_Length_Days <= Max_EDS_Sentence_Days
         and MoJ.Offence = Standard
         and HMPPS.Recall_Active)
      and then
      (if Reason = Pre_Parole_Window then
         Days_Until_Parole = 0
         and Records_Agree(MoJ, HMPPS, Probation, Parole_Board, Citizen)
         and MoJ.Sentence_Length_Days >= Min_EDS_Sentence_Days
         and MoJ.Sentence_Length_Days <= Max_EDS_Sentence_Days
         and MoJ.Offence = Standard
         and not HMPPS.Recall_Active
         and Context.As_Of_Date < Parole_Eligibility_Day(MoJ.Sentence_Start, MoJ.Sentence_Length_Days) - Day_Number(Parole_Window_Days))
      and then
      (if Reason = Risk_Or_Probation_Failed then
         Days_Until_Parole = 0
         and Records_Agree(MoJ, HMPPS, Probation, Parole_Board, Citizen)
         and MoJ.Sentence_Length_Days >= Min_EDS_Sentence_Days
         and MoJ.Sentence_Length_Days <= Max_EDS_Sentence_Days
         and MoJ.Offence = Standard
         and not HMPPS.Recall_Active
         and Context.As_Of_Date >= Parole_Eligibility_Day(MoJ.Sentence_Start, MoJ.Sentence_Length_Days) - Day_Number(Parole_Window_Days)
         and (not Parole_Board.Risk_Assessment_Passed or not Probation.Approved_Address_Available))
      and then
      (if Reason = Eligible_For_Parole_Board_Referral then
         Records_Agree(MoJ, HMPPS, Probation, Parole_Board, Citizen)
         and MoJ.Sentence_Length_Days >= Min_EDS_Sentence_Days
         and MoJ.Sentence_Length_Days <= Max_EDS_Sentence_Days
         and MoJ.Offence = Standard
         and not HMPPS.Recall_Active
         and Context.As_Of_Date >= Parole_Eligibility_Day(MoJ.Sentence_Start, MoJ.Sentence_Length_Days) - Day_Number(Parole_Window_Days)
         and Parole_Board.Risk_Assessment_Passed
         and Probation.Approved_Address_Available
         and Days_Until_Parole = 0);

end Parole_Eligibility;
