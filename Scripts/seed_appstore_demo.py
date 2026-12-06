#!/usr/bin/env python3
import json
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime, timedelta, timezone

BASE_URL = "http://127.0.0.1:8002/api/v1/"
USERNAME = "appstoredemo"
PASSWORD = "AppStoreDemo123!"
PROTOCOL_TITLE = "Expression and purification of Rab10 (1-181)"


def api_url(path: str) -> str:
    return BASE_URL + path


def die(message: str) -> None:
    print(f"ERROR: {message}", file=sys.stderr)
    sys.exit(1)


SECTIONS = [
    {
        "name": "Overnight culture",
        "steps": [
            {
                "description": '<p>Using a <span class="component-amount">200 µL</span>  pipette tip, remove one of the colonies from the plate and drop the tip into <span class="component-amount">300 mL</span>  LB broth medium, supplemented with <span class="component-amount">50 mg/L</span>  kanamycin.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Incubate at  <span class="component-temperature">37 °C</span>  with  <span class="component-centrifuge">180 rpm,  °C, </span>  -  <span class="component-centrifuge">200 rpm,  °C, </span>  rotational shaking <span class="component-duration">Overnight</span> .</p><figure><div class="component-note"><p>The culture medium should become totally opaque in the morning.</p></div> </figure><figure></figure><figure></figure><figure></figure><figure></figure><p></p>',
                "duration": 14400,
            },
        ],
    },
    {
        "name": "Phosphorylation",
        "steps": [
            {
                "description": '<p></p><figure><div class="component-note"><p>In order to produce <span class="component-amount">1 mg</span>  of phosphorylated Rab10, it is necessary to phosphorylate <span class="component-amount">9.0 mg</span>  -<span class="component-amount">10.0 mg</span>  of purified Rab10 protein and then repurify the phosphorylated species. Hence the Rab10 protein from <span class="component-amount">36 L</span>  of bacterial culture is required and must be prepared first. We combine the Rab10 protein from three <span class="component-amount">12 L</span>  preparations for this purpose.</p><p></p></div> </figure><p>Mix <span class="component-amount">10 mg</span>  (<span class="component-amount">4 mL</span>  of Rab10 protein at <span class="component-amount">2.5 mg</span> ) in SEC buffer I with <span class="component-amount">4.0 mg</span>  of His-MST3 protein (  <span class="component-concentration">3.5 mg/mL</span> ), <span class="component-amount">0.25 mL</span>   <span class="component-concentration">1 Molarity (M)</span>  Tris <span class="component-ph">pH 8.0</span>  ( <span class="component-concentration">50 millimolar (mM)</span>  f.c.), <span class="component-amount">55 µL</span>   <span class="component-concentration">1 Molarity (M)</span>  MgCl<sub>2</sub> (  <span class="component-concentration">10 millimolar (mM)</span>  f.c.), and <span class="component-amount">55 µL</span>   <span class="component-concentration">0.2 Molarity (M)</span>  ATP ( <span class="component-concentration">2 millimolar (mM)</span>  f.c.) and incubate at  <span class="component-temperature">28 °C</span>  for <span class="component-duration">16:00:00</span>  – <span class="component-duration">20:00:00</span> .</p><p></p>',
                "duration": 129600,
            },
            {
                "description": '<p></p><figure><div class="component-note"><p>Although MST3 is not a very potent Rab10 kinase, 90% of the Rab protein does become phosphorylated in these conditions.</p></div> </figure><p>After the phosphorylation reaction is completed, remove the kinase by depletion over a <span class="component-amount">1 mL</span>  Ni-agarose bed.</p><figure><div class="component-note"><p>Some losses occur, but <span class="component-amount">8 mg</span>  of phosphorylated Rab10 can be recovered.</p><p></p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
        ],
    },
    {
        "name": "Transformation of plasmid into competent bacteria",
        "steps": [
            {
                "description": '<p>Mix <span class="component-amount">10 µL</span>  of pET28a 6HIS Thrombin Rab10 1-181 plasmid (around  <span class="component-concentration">50 ng/µl</span> ) with <span class="component-amount">50 µL</span> -<span class="component-amount">100 µL</span>  of the competent BL21(DE3) cells and incubate  <span class="component-temperature">On ice</span>  for <span class="component-duration">00:30:00</span> .</p><p></p>',
                "duration": 1800,
            },
            {
                "description": '<p>Transfer the vial to a heat block equilibrated at  <span class="component-temperature">42 °C</span>  and leave for <span class="component-duration">00:00:50</span> .</p><p></p>',
                "duration": 50,
            },
            {
                "description": '<p>Transfer the vial back into ice and add <span class="component-amount">1 mL</span>  SOC medium and mix gently.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Incubate for <span class="component-duration">04:00:00</span>  at  <span class="component-temperature">37 °C</span>   for recovery.</p><p></p>',
                "duration": 14400,
            },
            {
                "description": '<p>Plate <span class="component-amount">0.1 mL</span>  of the transformation onto a LB broth/agar plate supplemented with  <span class="component-concentration">50 µg/ml</span>  kanamycin.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Leave the plate <span class="component-duration">Overnight</span>  in a  <span class="component-temperature">37 °C</span>  incubator.</p><p></p>',
                "duration": 14400,
            },
        ],
    },
    {
        "name": "Quality control",
        "steps": [
            {
                "description": '<p>Separate <span class="component-amount">3 µg</span>  of the protein on a 4% - 20% Tris Glycine SDS-polyacrylamid gel and stain with Instant Blue (Figure 4a).</p><figure><div class="component-note"><p>The protein should be &gt;95% homogeneous.</p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Separate a <span class="component-amount">3 µg</span>  of unphosphorylated Rab10 (1-181) and <span class="component-amount">3 µg</span>  of unphosphorylated Rab10 (1-181) on a 12% Phos-tag SDS-Polyacrylamid gel that separates phosphorylated and non-phosphorylated Rab proteins, run as described previously (Ito et al. 2016) (Figure 4b).</p><figure><div class="component-note"><p>The migration of the phosphorylated and non-phosphorylated pRab10 proteins can clearly be distinguished.</p></div> </figure><p></p>',
                "duration": 0,
            },
        ],
    },
    {
        "name": "Preparation of cell lysate and pulldown of His-Rab10 on Ni-agarose",
        "steps": [
            {"description": "<p>Slowly thaw the vials with the cell suspension in cold water.</p>", "duration": 0},
            {
                "description": '<p>After thawing chill suspension  <span class="component-temperature">On ice</span>  and then sonicate, using a probe sonicator (Cell disruptor).</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Settings: 6 – 8 pulses of <span class="component-duration">00:00:15</span>  with <span class="component-duration">00:00:15</span>  pauses. Set the amplitude to 50%.</p><p></p>',
                "duration": 30,
            },
            {
                "description": '<p>Transfer the sonicated suspension into <span class="component-amount">50 mL</span>  Beckman polypropylene centrifuge vials and sediment the insoluble material by centrifugation for <span class="component-duration">00:25:00</span>  at  <span class="component-centrifuge">40000 x g,  °C, </span>  an  <span class="component-temperature">4 °C</span>  using a 25.50 or a 30.50 rotor in a Beckman Avanti centrifuge.</p><p></p>',
                "duration": 1500,
            },
            {
                "description": '<p>Recover the supernatants by carefully decanting them into a <span class="component-amount">500 mL</span>  Corning PP conical centrifuge tube.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>During the centrifugation step equilibrate <span class="component-amount">3.0 mL</span>  Ni-agarose <span class="component-amount">6 mL</span>  of a 50% slurry, sufficient for a <span class="component-amount">12 L</span>  expression) by washing it three times with Milli Q water and once with cell collection buffer.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Add a 50% slurry of the washed Ni-agarose in collection buffer to the lysate and incubate the mix on a Roller Mixer for <span class="component-duration">01:30:00</span>  in a cold room set at  <span class="component-temperature">4 °C</span> .</p><p></p>',
                "duration": 5400,
            },
            {"description": "<p>Avoid excessive agitation and especially formation of foam.</p>", "duration": 0},
            {"description": "<p>In the meanwhile, prepare and chill the Ni-wash buffer.</p>", "duration": 0},
            {
                "description": "<p>Carefully sediment the Ni-agarose by centrifugation using a Beckman J6 with a 4.2 rotor and suitable adaptors.</p>",
                "duration": 0,
            },
            {
                "description": '<p>Centrifuge at  <span class="component-centrifuge">1000 rpm,  °C, </span>  for <span class="component-duration">00:05:00</span>  at  <span class="component-temperature">4 °C</span> .</p><p></p>',
                "duration": 300,
            },
            {
                "description": '<p>Remove the lid and carefully remove the supernatant containing the depleted lysate using a <span class="component-amount">25 mL</span>  pipette, being careful not to disturb the Ni-agarose.</p><p></p>',
                "duration": 0,
            },
            {"description": '<p>Add <span class="component-amount">6 mL</span>  of Ni-wash buffer.</p><p></p>', "duration": 0},
            {
                "description": '<p>Prepare a <span class="component-amount">1000 µL</span>  pipette tip by removing <span class="component-amount">5 mm</span>  – <span class="component-amount">7 mm</span>  from the pointed end using scissors.</p><figure><div class="component-note"><p> This allows it to be used to facilely resuspend the agarose.</p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Resuspend the Ni-agarose using a P1000 with such a modified blue tip and aliquot the Ni-agarose into a <span class="component-amount">15 mL</span>  centrifuge vial.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Wash out any remaining agarose from the large vial with <span class="component-amount">1 mL</span>  of Ni-wash buffer and pool with the first batch to maximise recovery.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Fill the <span class="component-amount">15 mL</span>  vial to the top with Ni-wash buffer, mix well and sediment resin by centrifugation at  <span class="component-centrifuge">1000 x g,  °C, </span>  for <span class="component-duration">00:01:00</span>  using an Eppendorf 5810 R centrifuge.</p><p></p>',
                "duration": 60,
            },
            {
                "description": "<p>Remove the Ni-wash buffer with a thin vacuum line and replace with fresh Ni-wash buffer. Repeat this step 5 times in total to thoroughly wash the resin.</p>",
                "duration": 0,
            },
            {
                "description": '<p>Remove all Ni-wash buffer without disturbing the agarose bed and add <span class="component-amount">1 mL</span>  of Ni-wash buffer.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Add 100U = <span class="component-amount">100 µL</span>  Thrombin solution (1000 Units per ml) to the Ni-agarose and mix carefully but well.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Incubate the Ni-agarose with Thrombin for <span class="component-duration">02:00:00</span>  at ambient temperature (  <span class="component-temperature">20 °C</span>  –  <span class="component-temperature">24 °C</span>  ) and mix occasionally.</p><p></p>',
                "duration": 7200,
            },
            {
                "description": '<p>Transfer the Ni-agarose into a Biorad <span class="component-amount">5 mL</span>  Polyprep column and let the digested protein drip into a fresh <span class="component-amount">15 mL</span>  vial.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Wash out the original <span class="component-amount">15 mL</span>  vial with <span class="component-amount">2 mL</span>  Ni-wash buffer and pool with the Ni-agarose in the Polyprep column. This improves recovery.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Finally, after the Ni-agarose has settled down add another <span class="component-amount">2 mL</span>  of Ni-wash buffer to recover any remaining digested protein.</p><figure><div class="component-note"><p> At this stage there should be <span class="component-amount">5 mL</span>  – <span class="component-amount">6 mL</span>  of a protein solution at  <span class="component-concentration">1 mg/mL</span>  -  <span class="component-concentration">2 mg/mL</span> .</p><p></p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
        ],
    },
    {
        "name": "Chromatography on a Source 15 S HR10/10 column to separate phospho species",
        "steps": [
            {
                "description": "<p>In order to separate the phospho species from each other and from the remaining unphosphorylated protein, employ cation exchange chromatography using a Source 15 S column.</p>",
                "duration": 0,
            },
            {
                "description": '<p>To this end, pack an empty HR10/10 or GL 10/100 column with <span class="component-amount">10 mL</span>  Source 15 S resin and use vacuum suction to obtain a homogenous well packed resin bed.</p><figure><div class="component-note"><p>Ion exchange chromatography is a concentrating method, hence the load volume is not critical.</p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
            {
                "description": "<p>Therefore, dilute the monomeric Rab10 sample into the Low Salt buffer to reduce the ionic strength sufficiently for the protein to bind.</p>",
                "duration": 0,
            },
            {
                "description": "<p>Equilibrate the Source 15 S HR10/10 with the IEX- buffers using an Äkta Pure or Purifier.</p>",
                "duration": 0,
            },
            {
                "description": "<p>Dilute the pRab10 protein isolated from the gel filtration step tenfold into the IEX-Low Salt buffer.</p>",
                "duration": 0,
            },
            {
                "description": '<p>Apply aliquots equivalent to <span class="component-amount">3 mg</span>  to the S-column at a flowrate of <span class="component-amount">2 ml/min</span> .</p><figure><div class="component-note"><p>Two column runs may be necessary.</p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Develop the column at the same flow rate with a shallow <span class="component-amount">100 mL</span>  gradient to 30% IEX-High Salt buffer collecting <span class="component-amount">1.0 mL</span>  fractions.</p><figure><div class="component-note"><p>Generally, up to four peaks are resolved see Figure 3. The dominant peak eluting at 15 mS/cm (here <span class="component-amount">148 mL</span> ) represents single phosphorylated Rab10.</p></div> </figure><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Pool the fractions containing pRab10 protein.</p><figure><div class="component-note"><p> Protein yield should exceed <span class="component-amount">1.0 mg</span> .</p><p></p></div> </figure><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Supplement GTPgS to  <span class="component-concentration">1 micromolar (µM)</span>  or GDP to  <span class="component-concentration">1 micromolar (µM)</span>  as required.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Aliquot into convenient batches, freeze in liquid nitrogen and store at  <span class="component-temperature">-70 °C</span> .</p><p></p>',
                "duration": 0,
            },
        ],
    },
    {
        "name": "Isolation of monomeric Rab10 (1-181) by Size Exclusion Chromatography",
        "steps": [
            {
                "description": '<p></p><figure><div class="component-note"><p>The recovered, untagged Rab10 is a mix of aggregated Rab10 (MW &gt; 100 kDa), Thrombin (native Mw 37 kDa) and monomeric Rab10 1-181 (Mw 22.9 kDa).</p></div> </figure><p>Equilibrate a Superdex 75 HiPrep (XK 16/60) column in SEC buffer I.</p>',
                "duration": 0,
            },
            {
                "description": '<p>Apply the digested Rab10 sample either in 2 x <span class="component-amount">3 mL</span>  or as 1 x <span class="component-amount">6 mL</span>  to the column and develop the column at a flowrate of <span class="component-amount">1.2 ml/min</span> .</p><figure><div class="component-note"><p>We normally observe a substantial amount of protein eluting at the void volume and thereafter.</p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>However, seperate the monomeric Rab10 from these aggregates and contaminants and elutes at around <span class="component-amount">84 mL</span>  (Figure 1). Collect the fractions of this peak.</p><figure><div class="component-note"><p>We normally obtain <span class="component-amount">3.0 mg</span>  – <span class="component-amount">3.8 mg</span>  of monomeric Rab10 from such preparation from <span class="component-amount">12 L</span>  of bacterial culture.</p></div> </figure><p></p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Pool and concentrate the protein using Amicon Ultra 3000 Da MWCO filters.</p><figure><div class="component-note"><p>The protein tolerates concentration to  <span class="component-concentration">5.0 mg/mL</span>  and more. It can be frozen in liquid nitrogen and stored at  <span class="component-temperature">-70 °C</span> .</p><p></p></div> </figure><p></p>',
                "duration": 0,
            },
        ],
    },
    {
        "name": "Collection of cells and preparation of lysate",
        "steps": [
            {
                "description": '<p>The following morning prepare <span class="component-amount">0.5 L</span>  of cell collection buffer and chill  <span class="component-temperature">On ice</span> .</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Decant the content of the <span class="component-amount">2 L</span>  conical flasks into <span class="component-amount">1 L</span>  Beckman centrifuge pots, close the pots with their screwcap lids and sediment the cells by centrifugation for <span class="component-duration">00:25:00</span>  at  <span class="component-temperature">4 °C</span>  at  <span class="component-centrifuge">4200 rpm,  °C, </span>  using a Beckman J6 centrifuge with the 6 x <span class="component-amount">1 L</span>  rotor (4.2).</p><p></p>',
                "duration": 1500,
            },
            {
                "description": '<p>Collect and open the pots and carefully decant the spent supernatant medium back into the flasks.</p><figure><div class="component-note"><p>The flasks can now be sent for cleaning and autoclaving. The cell sediment in the pots is expected to have a volume of <span class="component-amount">3 mL</span>  – <span class="component-amount">6 mL</span> .</p><p></p></div> </figure><p></p>',
                "duration": 0,
            },
            {"description": '<p>Add <span class="component-amount">18 mL</span>  of cold cell collection buffer to the sediment.</p><p></p>', "duration": 0},
            {
                "description": '<p>Transfer the <span class="component-amount">1 L</span>  pots to the Infors incubator and set the temperature to  <span class="component-temperature">14 °C</span>  and the rotation to  <span class="component-centrifuge">110 rpm,  °C, </span> .</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Leave the pots for <span class="component-duration">00:30:00</span> , after which time the cell sediment should have completely resuspended.</p><p></p>',
                "duration": 1800,
            },
            {
                "description": '<p>Pool all suspensions into one of the 12 pots using a <span class="component-amount">25 mL</span>  pipette and a good pipettor.</p><p></p>',
                "duration": 0,
            },
            {
                "description": "<p>If any of the sediments has not well resuspended, pipette up and down close to the bottom of the pots.</p>",
                "duration": 0,
            },
            {
                "description": '<p>Supplement NaCl to  <span class="component-concentration">0.4 Molarity (M)</span>  final concentration and add glycerol to 10% final concentration and mix well.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Aliquot <span class="component-amount">45 mL</span>  into <span class="component-amount">50 mL</span>  centrifuge vials and freeze them in liquid nitrogen for <span class="component-duration">00:20:00</span> .</p><p></p>',
                "duration": 1200,
            },
            {
                "description": '<p>Store at  <span class="component-temperature">-20 °C</span>  for up to <span class="component-duration">672:00:00</span> . </p><figure><div class="component-note"><p>The freezing and subsequent thawing step breaks up the cells and improves yield.</p></div> </figure><p></p><p></p>',
                "duration": 2419200,
            },
        ],
    },
    {
        "name": "Repurification and buffer exchange by Size Exclusion Chromatography",
        "steps": [
            {
                "description": '<p>Apply the protein to a Superdex 75 column, equilibrate this time in SEC buffer II.</p><figure><div class="component-note"><p>This step removes the ATP and ADP, any remaining MST3 and replaces the buffer system. There are two important changes compared to SEC buffer I: firstly the buffer system is MES at <span class="component-ph">pH 5.6</span>  and not Tris at <span class="component-ph">pH 7.5</span> . This is to protonise the Rab10 protein in preparation for the next cation exchange step and Tris is not a suitable buffer system for cation exchange chromatography. Secondly, SEC buffer II does not contain L-arginine, which would interfere with the subsequent cation-exchange step. Figure 2 shows that the pRab10 protein elutes at <span class="component-amount">85 mL</span> , exactly where the Rab10 would elute.</p></div> </figure><p></p>',
                "duration": 0,
            },
        ],
    },
    {
        "name": "Set up cells and induce expression",
        "steps": [
            {
                "description": '<p>Decant 12 x <span class="component-amount">1 L</span>  LB broth medium into 12 x <span class="component-amount">2 L</span>  conical flasks.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Supplement each flask/litre with <span class="component-amount">1 mL</span>  of  <span class="component-concentration">50 mg/mL</span>  Kanamycin Monosulphate.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Mix and add <span class="component-amount">10 mL</span>  – <span class="component-amount">25 mL</span>  of the overnight culture into each flask.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Incubate for <span class="component-duration">04:00:00</span>  at  <span class="component-temperature">37 °C</span> , using an Infors Shaker-Incubator set at  <span class="component-centrifuge">200 rpm,  °C, </span> .</p><p></p>',
                "duration": 14400,
            },
            {
                "description": '<p>Sample two or three of the expressions by removing <span class="component-amount">1 mL</span>  medium and comparing the optical density at <span class="component-amount">600 nm</span>  with fresh LB medium, using a WPA cell densitometer or a spectrometer.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>When the OD<sub>600</sub> has reached 0.7-0.9, change the temperature setting of the Infors incubator to  <span class="component-temperature">16 °C</span>  and incubate the cells for at least another hour, all the while shaking at  <span class="component-centrifuge">200 rpm,  °C, </span> .</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>When the flasks have cooled down to  <span class="component-temperature">20 °C</span>  or lower, induce Rab10 expression by supplementing the medium with  <span class="component-concentration">0.1 millimolar (mM)</span>  IPTG, e.g. with <span class="component-amount">100 µL</span>  of a  <span class="component-concentration">1 Molarity (M)</span>  IPTG stock solution to each litre.</p><p></p>',
                "duration": 0,
            },
            {
                "description": '<p>Leave the cells to express the protein for <span class="component-duration">Overnight</span>  at  <span class="component-temperature">16 °C</span> .</p><p></p>',
                "duration": 14400,
            },
        ],
    },
]

REAGENTS = [
    {"name": "LB Broth Medium", "unit": "mL", "quantity": 300, "attach": [(0, 0), (9, 0)]},
    {"name": "Kanamycin Monosulphate", "unit": "mg/L", "quantity": 50, "attach": [(0, 0), (2, 4), (9, 1)]},
    {"name": "pET28a-6HIS-Thrombin-Rab10(1-181) Plasmid", "unit": "µL", "quantity": 10, "attach": [(2, 0)]},
    {"name": "BL21(DE3) Competent Cells", "unit": "µL", "quantity": 100, "attach": [(2, 0)]},
    {"name": "SOC Medium", "unit": "mL", "quantity": 1, "attach": [(2, 2)]},
    {"name": "His-MST3 Kinase", "unit": "mg", "quantity": 4, "attach": [(1, 0)]},
    {"name": "Tris-HCl Buffer (1M, pH 8.0)", "unit": "mL", "quantity": 0.25, "attach": [(1, 0)]},
    {"name": "Magnesium Chloride (1M)", "unit": "µL", "quantity": 55, "attach": [(1, 0)]},
    {"name": "ATP (0.2M)", "unit": "µL", "quantity": 55, "attach": [(1, 0)]},
    {"name": "Ni-Agarose Resin", "unit": "mL", "quantity": 3, "attach": [(4, 6)]},
    {"name": "Ni-Wash Buffer", "unit": "mL", "quantity": 6, "attach": [(4, 12)]},
    {"name": "Thrombin Solution (1000 U/mL)", "unit": "µL", "quantity": 100, "attach": [(4, 19)]},
    {"name": "Source 15S Resin", "unit": "mL", "quantity": 10, "attach": [(5, 1)]},
    {"name": "IPTG (1M Stock)", "unit": "µL", "quantity": 100, "attach": [(9, 6)]},
]

STORAGE_LOCATIONS = [
    {"name": "Cold Room Shelf A", "type": "shelf"},
    {"name": "-20°C Freezer", "type": "freezer"},
    {"name": "Chemical Cabinet", "type": "box"},
]

INSTRUMENTS = [
    {
        "name": "Probe Sonicator (Cell Disruptor)",
        "description": "Used for cell lysis by sonication.",
        "booking_description": "Sonicating cell suspension (Preparation of cell lysate)",
        "start_offset_hours": 1,
        "duration_minutes": 20,
    },
    {
        "name": "Beckman Avanti Centrifuge",
        "description": "High-speed centrifuge with 25.50/30.50 rotors.",
        "booking_description": "Sedimenting insoluble material (Preparation of cell lysate)",
        "start_offset_hours": 2,
        "duration_minutes": 25,
    },
    {
        "name": "Roller Mixer",
        "description": "Cold-room roller mixer for resin incubations.",
        "booking_description": "Ni-agarose pulldown incubation (Preparation of cell lysate)",
        "start_offset_hours": 3,
        "duration_minutes": 90,
    },
    {
        "name": "ÄKTA Pure (Chromatography System)",
        "description": "FPLC system for ion-exchange and size-exclusion chromatography.",
        "booking_description": "Source 15S cation-exchange run (Chromatography on Source 15S)",
        "start_offset_hours": 5,
        "duration_minutes": 120,
    },
    {
        "name": "Infors Shaker-Incubator",
        "description": "Temperature- and shaking-controlled incubator for expression cultures.",
        "booking_description": "Induction and expression (Set up cells and induce expression)",
        "start_offset_hours": 8,
        "duration_minutes": 240,
    },
]

SESSION_NAME = "Rab10 Prep, Batch 12"

PROJECT_NAME = "Rab10 Structural Studies"
QC_LAB_GROUP_NAME = "Rab10 Demo Lab"
QC_JOB_NAME = "QC Metadata Review"
QC_TEMPLATE_NAME = "QC Metadata Review Template"


def http_request(method, url, body=None, headers=None, timeout=30):
    data = json.dumps(body).encode("utf-8") if body is not None else None
    req = urllib.request.Request(url, data=data, method=method)
    req.add_header("Content-Type", "application/json")
    for key, value in (headers or {}).items():
        req.add_header(key, value)
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            status = resp.status
            payload = resp.read()
    except urllib.error.HTTPError as e:
        status = e.code
        payload = e.read()
    text = payload.decode("utf-8", errors="replace")
    parsed = None
    if text:
        try:
            parsed = json.loads(text)
        except json.JSONDecodeError:
            parsed = None
    return status, text, parsed


def main() -> None:
    print(f"Logging in as {USERNAME}...")
    status, text, parsed = http_request(
        "POST", api_url("auth/login/"), body={"username": USERNAME, "password": PASSWORD}
    )
    if status != 200:
        die(f"login failed: {status} {text}")
    access_token = parsed["access_token"]

    print("Exchanging for a device token...")
    status, text, parsed = http_request(
        "POST",
        api_url("device-tokens/"),
        body={"label": "AppStore Demo Seed Script", "description": "", "permission": "write"},
        headers={"Authorization": f"Bearer {access_token}"},
    )
    if status not in (200, 201):
        die(f"device token creation failed: {status} {text}")
    device_token = parsed["token"]
    auth = {"Authorization": f"DeviceToken {device_token}"}

    def post(path, body):
        status, text, parsed = http_request("POST", api_url(path), body=body, headers=auth)
        if status not in (200, 201):
            die(f"POST {path} failed: {status} {text}")
        return parsed

    def get(path, params=None):
        url = api_url(path)
        if params:
            url += "?" + urllib.parse.urlencode(params)
        status, text, parsed = http_request("GET", url, headers=auth)
        if status != 200:
            die(f"GET {path} failed: {status} {text}")
        return parsed

    def patch(path, body):
        status, text, parsed = http_request("PATCH", api_url(path), body=body, headers=auth)
        if status not in (200, 201):
            die(f"PATCH {path} failed: {status} {text}")
        return parsed

    def seed_qc_job() -> None:
        print("Checking for an existing QC metadata review job...")
        existing_jobs = get("instrument-jobs/", params={"search": QC_JOB_NAME})
        for item in existing_jobs.get("results", []):
            if item["job_name"] == QC_JOB_NAME:
                print(f"Job '{QC_JOB_NAME}' already exists (id {item['id']}) for this user, skipping.")
                return

        print(f"Creating lab group '{QC_LAB_GROUP_NAME}'...")
        lab_group_dto = post(
            "lab-groups/", {"name": QC_LAB_GROUP_NAME, "description": "Demo lab group", "allow_process_jobs": True}
        )
        lab_group_id = lab_group_dto["id"]
        print(f"  lab group id {lab_group_id}")

        print(f"Creating project '{PROJECT_NAME}'...")
        project_dto = post(
            "projects/",
            {"project_name": PROJECT_NAME, "project_description": "QC and metadata tracking for Rab10 batches"},
        )
        project_id = project_dto["id"]
        print(f"  project id {project_id}")

        print(f"Creating job '{QC_JOB_NAME}'...")
        job_dto = post(
            "instrument-jobs/",
            {"job_type": "analysis", "job_name": QC_JOB_NAME, "project": project_id, "lab_group": lab_group_id},
        )
        job_id = job_dto["id"]
        print(f"  job id {job_id}")

        print(f"Creating reusable template '{QC_TEMPLATE_NAME}' from the 'human' schema (has characteristics[organism])...")
        template_dto = post(
            "metadata-table-templates/create_from_schema/", {"name": QC_TEMPLATE_NAME, "schemas": ["human"]}
        )
        template_id = template_dto["id"]
        patch(f"metadata-table-templates/{template_id}/", {"visibility": "group", "lab_group": lab_group_id})
        print(f"  template id {template_id} (shared with '{QC_LAB_GROUP_NAME}')")

    print("Checking for an existing demo protocol...")
    existing = get("protocols/", params={"search": PROTOCOL_TITLE})
    for item in existing.get("results", []):
        if item["protocol_title"] == PROTOCOL_TITLE:
            print(f"Protocol '{PROTOCOL_TITLE}' already exists (id {item['id']}) for this user, skipping seed.")
            print("Delete it first (or use a fresh account) if you want to re-seed from scratch.")
            seed_qc_job()
            return

    print(f"Creating protocol '{PROTOCOL_TITLE}'...")
    protocol = post("protocols/", {"protocol_title": PROTOCOL_TITLE, "protocol_description": None, "enabled": True})
    protocol_id = protocol["id"]
    print(f"  protocol id {protocol_id}")

    step_ids = {}
    for section_index, section in enumerate(SECTIONS):
        section_dto = post(
            "sections/",
            {
                "protocol": protocol_id,
                "section_description": section["name"],
                "section_duration": None,
                "order": section_index,
            },
        )
        section_id = section_dto["id"]
        print(f"  section {section_index} '{section['name']}' -> id {section_id}")
        for step_index, step in enumerate(section["steps"]):
            step_dto = post(
                "steps/",
                {
                    "protocol": protocol_id,
                    "step_section": section_id,
                    "step_description": step["description"],
                    "step_duration": step["duration"],
                    "order": step_index,
                },
            )
            step_ids[(section_index, step_index)] = step_dto["id"]
        print(f"    {len(section['steps'])} steps created")

    print("Creating instruments...")
    instrument_ids = []
    for instrument in INSTRUMENTS:
        dto = post(
            "instruments/",
            {
                "instrument_name": instrument["name"],
                "instrument_description": instrument["description"],
                "enabled": True,
                "accepts_bookings": True,
                "allow_overlapping_bookings": False,
            },
        )
        instrument_ids.append(dto["id"])
        print(f"  {instrument['name']} -> id {dto['id']}")

    print("Creating storage locations...")
    storage_ids = []
    for location in STORAGE_LOCATIONS:
        dto = post(
            "storage-objects/",
            {"object_name": location["name"], "object_type": location["type"], "object_description": None, "stored_at": None},
        )
        storage_ids.append(dto["id"])
        print(f"  {location['name']} -> id {dto['id']}")

    print("Creating reagents and attaching them to steps...")
    for i, reagent in enumerate(REAGENTS):
        reagent_dto = post("reagents/", {"name": reagent["name"], "unit": reagent["unit"]})
        reagent_id = reagent_dto["id"]

        storage_id = storage_ids[i % len(storage_ids)]
        post(
            "stored-reagents/",
            {
                "reagent": reagent_id,
                "storage_object": storage_id,
                "quantity": reagent["quantity"],
                "barcode": None,
                "expiration_date": None,
                "low_stock_threshold": None,
                "shareable": False,
                "access_all": False,
                "notify_on_low_stock": False,
            },
        )

        for section_index, step_index in reagent["attach"]:
            step_id = step_ids.get((section_index, step_index))
            if step_id is None:
                print(f"  WARNING: no step at ({section_index}, {step_index}) for {reagent['name']}")
                continue
            post(
                "step-reagents/",
                {
                    "step": step_id,
                    "reagent_id": reagent_id,
                    "quantity": reagent["quantity"],
                    "scalable": False,
                    "scalable_factor": 1.0,
                },
            )
        print(f"  {reagent['name']} -> id {reagent_id}, attached to {len(reagent['attach'])} step(s)")

    print("Booking instruments for today...")
    now = datetime.now(timezone.utc)
    for instrument, instrument_id in zip(INSTRUMENTS, instrument_ids):
        start = now + timedelta(hours=instrument["start_offset_hours"])
        end = start + timedelta(minutes=instrument["duration_minutes"])
        post(
            "instrument-usage/",
            {
                "instrument": instrument_id,
                "time_started": start.isoformat(),
                "time_ended": end.isoformat(),
                "description": instrument["booking_description"],
                "maintenance": False,
            },
        )
        print(f"  booked {instrument['name']} {start.strftime('%H:%M')}–{end.strftime('%H:%M')}")

    print(f"Creating session '{SESSION_NAME}'...")
    session_dto = post("sessions/", {"name": SESSION_NAME, "enabled": True, "protocols": [protocol_id]})
    print(f"  session id {session_dto['id']}")

    seed_qc_job()

    print("\nDone. Seeded:")
    print(f"  1 protocol ({len(SECTIONS)} sections, {sum(len(s['steps']) for s in SECTIONS)} steps)")
    print(f"  {len(INSTRUMENTS)} instruments, each booked for today")
    print(f"  {len(STORAGE_LOCATIONS)} storage locations, {len(REAGENTS)} reagents")
    print("  1 session")
    print(f"  1 lab group ('{QC_LAB_GROUP_NAME}'), 1 project ('{PROJECT_NAME}'), 1 job ('{QC_JOB_NAME}')")
    print(f"  1 reusable template ('{QC_TEMPLATE_NAME}', from the 'human' schema, includes characteristics[organism])")


if __name__ == "__main__":
    main()
