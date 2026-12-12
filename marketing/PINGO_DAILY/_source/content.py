"""Pingo Daily: launch batch. 21 posts (6 carousels + 15 singles) across 10 series.

Every factual claim lists its source in `sources`. Evergreen facts were checked on 12 Dec 2026.
Slide types are drawn by build.py.
"""

SERIES = {
    # key: (name, bg, fg, accent, card, motif)
    "explains": ("Pingo Explains", "#2F6690", "#FFFFFF", "#F2C46D", "#FFFFFF", "steps"),
    "unpacked": ("Mzansi Unpacked", "#0B7470", "#FFFFFF", "#F2C46D", "#FFFFFF", "stripe"),
    "question": ("The Daily Question", "#F2C46D", "#1B1C1E", "#1F4E73", "#FFFFFF", "qmark"),
    "dyk":      ("Did You Know?", "#FFF6E6", "#1B1C1E", "#B4581A", "#FFFFFF", "serif"),
    "money":    ("Money Matters", "#BFEBD6", "#10302A", "#0B5E3B", "#FFFFFF", "ledger"),
    "tech":     ("Tech Radar", "#1C2240", "#FFFFFF", "#9CC4E4", "#FFFFFF", "radar"),
    "borders":  ("Beyond Borders", "#9CC4E4", "#1C2240", "#9A3A12", "#FFFFFF", "grid"),
    "opinion":  ("Unpopular Opinion", "#FF6B4A", "#1B1C1E", "#FFF6E6", "#FFF6E6", "quote"),
    "how":      ("How Things Work", "#F3F5FA", "#1C2240", "#2F6690", "#FFFFFF", "blueprint"),
    "bigger":   ("The Bigger Picture", "#1B1C1E", "#FFFFFF", "#F2C46D", "#2A2B2F", "wide"),
}

POSTS = [
    # 1 ─────────────────────────────────────────────────────────────────────────────
    dict(series="explains", slug="Ship_to_Shelf", title="From ship to shelf",
         slides=[
            dict(t="cover", title="How your stuff gets from a ship to a <em>shop shelf</em>",
                 deck="Most things you buy spent weeks inside a steel box. Here’s the trip.", art="🚢"),
            dict(t="step", n=1, title="Packed into a box", body="A factory overseas loads goods into a standard 20- or 40-foot steel container. Shipping counts them in <b>TEUs</b>: “twenty-foot equivalent units”.", art="📦"),
            dict(t="step", n=2, title="Weeks at sea", body="Huge ships carry thousands of containers at a time. Moving goods in bulk this way is what keeps shipping each item cheap.", art="🌊"),
            dict(t="step", n=3, title="Durban: the big unload", body="Cranes lift each box onto the quay. Durban is the busiest container port in sub-Saharan Africa and handles about <b>60%</b> of South Africa’s container traffic.", art="🏗️"),
            dict(t="step", n=4, title="Customs, then inland", body="SARS checks the paperwork and duties. Then containers travel by truck up the N3 or by rail to inland terminals like City Deep in Joburg, then to warehouses and finally shops.", art="🚛"),
            dict(t="takeaway", title="Why it matters", body="Every link counts. If a port is congested, a crane breaks or a train is late, goods arrive late. The extra cost often ends up in the price you pay.",
                 question="What did you buy this week that probably arrived by ship?"),
         ],
         caption="Your phone, your sneakers, even your kettle probably spent weeks in a steel box 📦🚢 Swipe to see how goods travel from a ship in Durban to your local shop.",
         tags="#PingoDaily #PingoExplains #Logistics #Durban #SouthAfrica #LearnOnTikTok",
         sources=["Durban: busiest container port in sub-Saharan Africa, ~60% of SA container traffic: US International Trade Administration, South Africa Country Commercial Guide: Ports & Logistics (trade.gov); Port of Durban overview"]),

    # 2 ─────────────────────────────────────────────────────────────────────────────
    dict(series="how", slug="Load_Shedding_Physics", title="Why the power goes off on purpose",
         slides=[
            dict(t="cover", title="Why would anyone switch the power off <em>on purpose?</em>", deck="The physics behind load shedding.", art="⚡"),
            dict(t="step", n=1, title="A balancing act", body="Electricity is hard to store at grid scale, so power stations must produce what the country uses, <b>every second</b>. Supply and demand have to match.", art="⚖️"),
            dict(t="step", n=2, title="The 50 Hz heartbeat", body="South Africa’s grid runs at <b>50 hertz</b>. When demand is bigger than supply, that frequency drops. If it drops too far, power stations disconnect to protect themselves, and the problem snowballs.", art="〰️"),
            dict(t="step", n=3, title="The emergency brake", body="To prevent that, areas are switched off in rotation. Stage 1 sheds up to <b>1,000 MW</b>, Stage 2 up to <b>2,000 MW</b>, and so on.", art="🔌"),
            dict(t="takeaway", title="The alternative is worse", body="Load shedding protects against a total national blackout, which could take days to restart from scratch. More generation, better maintenance and solar on rooftops all help keep the balance.",
                 question="Did load shedding change how you use electricity for good?"),
         ],
         caption="Load shedding isn’t random. It’s an emergency brake that stops the whole grid from collapsing ⚡ Swipe for the 60-second physics lesson.",
         tags="#PingoDaily #HowThingsWork #LoadShedding #Electricity #Science #SouthAfrica",
         sources=["Stage definitions (Stage 1 up to 1,000 MW, Stage 2 up to 2,000 MW): Eskom statements, via gov.za", "Grid frequency 50 Hz: South African national grid standard"]),

    # 3 ─────────────────────────────────────────────────────────────────────────────
    dict(series="dyk", slug="Table_Mountain_Age", title="Table Mountain vs the Himalayas",
         slides=[dict(t="fact", kicker="GEOLOGY", big="Table Mountain’s rock is about <em>10× older</em> than the Himalayas.",
                      body="Its sandstone was laid down roughly 400–510 million years ago. The Himalayas only began rising about 50 million years ago, when India collided with Asia.",
                      foot="The mountain’s flat-topped shape is younger, but the rock is ancient.", art="🏔️")],
         caption="Cape Town’s famous mountain is made of rock older than the Himalayas, older than the dinosaurs, even older than trees 🏔️",
         tags="#PingoDaily #DidYouKnow #TableMountain #CapeTown #Geology #Science",
         sources=["Table Mountain Sandstone deposited ~510–400 million years ago: SANParks Table Mountain geology; SANBI Kirstenbosch geology", "Himalayas began forming ~50 million years ago (India–Asia collision): established geology"]),

    # 4 ─────────────────────────────────────────────────────────────────────────────
    dict(series="dyk", slug="12_Official_Languages", title="12 official languages",
         slides=[dict(t="grid12", kicker="LANGUAGE", big="South Africa has <em>12</em> official languages.",
                      body="The 12th, South African Sign Language, became official on 19 July 2023. SA was the 4th African country to recognise sign language as official.",
                      items=["isiZulu", "isiXhosa", "Afrikaans", "English", "Sepedi", "Setswana", "Sesotho", "Xitsonga", "siSwati", "Tshivenda", "isiNdebele", "SA Sign Language"],
                      question="How many can you greet someone in?")],
         caption="Twelve official languages 🇿🇦 and the newest is South African Sign Language. How many can you say ‘hello’ in? Drop it in the comments 👇",
         tags="#PingoDaily #DidYouKnow #SouthAfrica #Languages #SASL #Mzansi",
         sources=["SASL became the 12th official language on 19 July 2023 (Constitution Eighteenth Amendment): The Presidency / SAnews (gov.za)"]),

    # 5 ─────────────────────────────────────────────────────────────────────────────
    dict(series="money", slug="Inflation_R100", title="Inflation with a R100 basket",
         slides=[
            dict(t="cover", title="Why does R100 buy <em>less</em> every year?", deck="Inflation, explained with one shopping basket.", art="🛒"),
            dict(t="step", n=1, title="Prices creep up", body="Inflation is the general rise in prices over time. At 5% inflation, a basket that costs <b>R100</b> today costs about <b>R105</b> a year from now.", art="📈"),
            dict(t="stat", big="R61", label="what R100 is worth after 10 years at 5% inflation", body="Money sitting in a drawer doesn’t grow, so it slowly buys less. That’s why savings that earn interest matter.", src="Pingo calculation: R100 ÷ 1.05¹⁰"),
            dict(t="step", n=2, title="How the Reserve Bank fights it", body="When inflation runs hot, the SARB can raise the <b>repo rate</b>. Borrowing gets more expensive, spending slows, and price increases cool. Cutting the rate does the opposite.", art="🏦"),
            dict(t="step", n=3, title="A new target", body="In November 2025, government and the SARB set a new inflation target of <b>3%</b> (with 1 percentage point either side), replacing the old 3–6% range.", art="🎯", src="National Treasury & SARB, 12 Nov 2025"),
            dict(t="takeaway", title="Why it matters to you", body="Lower, steadier inflation means your salary and savings lose value more slowly. If your pay rises slower than inflation, you’re effectively earning less.",
                 question="Which price increase did you notice most this year?"),
         ],
         caption="Ever feel like R100 doesn’t go as far as it used to? You’re not imagining it 🛒 Swipe for inflation in 6 slides. (Education, not financial advice.)",
         tags="#PingoDaily #MoneyMatters #Inflation #PersonalFinance #SouthAfrica #Rand",
         sources=["New 3% inflation target ±1 pp, replacing 3–6%: National Treasury & SARB joint statement, 12 November 2025 (treasury.gov.za, gov.za)", "R61 figure: Pingo calculation, 100 / 1.05^10 = 61.4"]),

    # 6 ─────────────────────────────────────────────────────────────────────────────
    dict(series="money", slug="Start_at_20_or_30", title="Start at 20 or 30?",
         slides=[dict(t="bars", kicker="THE POWER OF TIME", title="R500 a month. Start at <em>20</em> or at <em>30</em>?",
                      bars=[("Start at 20", 3162040, "≈ R3.16 million", "You put in R240,000"), ("Start at 30", 1130244, "≈ R1.13 million", "You put in R180,000")],
                      body="Starting 10 years earlier means you put in only R60,000 more, but end up with nearly <b>3×</b> as much by 60. Growth earns growth: that’s compound interest.",
                      note="Illustration only: assumes 10% a year, compounded monthly, until age 60. Real returns vary, aren’t guaranteed, and inflation reduces real value. Not financial advice.")],
         caption="Same R500 a month, very different endings 💸 The secret ingredient isn’t money, it’s time. (Illustration, not financial advice.)",
         tags="#PingoDaily #MoneyMatters #CompoundInterest #Saving #PersonalFinance #SouthAfrica",
         sources=["Pingo calculation: future value of R500/month at 10% p.a. compounded monthly: 40 years ≈ R3,162,040; 30 years ≈ R1,130,244"]),

    # 7 ─────────────────────────────────────────────────────────────────────────────
    dict(series="tech", slug="AI_Voice_Scams", title="AI voice scams",
         slides=[dict(t="list", kicker="AI & SECURITY", title="That voice note sounds like your mom. Is it <em>really</em> her?",
                      items=[("Voices can be copied", "Some AI tools can imitate a voice from a short clip of audio, like a public video."),
                             ("Agree on a family code word", "A word only your family knows. Ask for it if a call feels off."),
                             ("Hang up and call back", "Use the number you already have saved, not the one that called."),
                             ("Urgency + money = red flag", "“I’m in trouble, send money now” is the classic script.")],
                      foot="Share this with someone who’d fall for it. No shame, these scams are good.")],
         caption="AI can now clone voices, and scammers know it 🎙️⚠️ Set a family code word today. Send this to your family group.",
         tags="#PingoDaily #TechRadar #AI #ScamAlert #CyberSecurity #SouthAfrica",
         sources=["Voice-cloning scams and code-word advice: widely reported consumer-protection guidance (e.g. banks and cybersecurity agencies). Evergreen safety advice."]),

    # 8 ─────────────────────────────────────────────────────────────────────────────
    dict(series="tech", slug="What_Is_The_Cloud", title="What is the cloud?",
         slides=[dict(t="flow", kicker="TECH, DEMYSTIFIED", title="“The cloud” is just <em>someone else’s computer.</em>",
                      nodes=[("📱", "You take a photo", "It’s saved on your phone first."), ("📡", "It travels the internet", "Through cell towers, fibre and undersea cables."),
                             ("🏢", "It lands in a data centre", "A building full of servers, with backup power and cooling."), ("🔁", "Copies are kept", "Usually in more than one place, in case a machine fails."),
                             ("💻", "You open it anywhere", "Any device you sign in on pulls it back down.")],
                      foot="Big cloud companies now run data centres in Johannesburg and Cape Town, so your data often doesn’t travel far.")],
         caption="‘It’s in the cloud’ = it’s on a computer in a big building somewhere ☁️🏢 Now you know.",
         tags="#PingoDaily #TechRadar #Cloud #TechExplained #DataCentre #LearnOnTikTok",
         sources=["Cloud data centre regions in South Africa (e.g. Microsoft Azure 2019, AWS Africa (Cape Town) 2020): provider announcements"]),

    # 9 ─────────────────────────────────────────────────────────────────────────────
    dict(series="borders", slug="Ships_Around_The_Cape", title="Why ships sailed around the Cape",
         slides=[
            dict(t="cover", title="The shortcut the world’s ships <em>stopped using</em>", deck="And why it brought them past Cape Town.", art="🧭"),
            dict(t="step", n=1, title="The shortcut", body="The Suez Canal and the Red Sea are the fastest sea route between Asia and Europe. It’s one of the busiest trade routes on the planet.", art="🗺️"),
            dict(t="step", n=2, title="What happened", body="From late 2023, attacks on commercial ships in the Red Sea by Yemen’s Houthi movement led many big shipping lines to avoid the route.", art="⚠️"),
            dict(t="step", n=3, title="The long way round", body="Sailing around the Cape of Good Hope instead added roughly <b>1–2 weeks</b> to Asia–Europe voyages, plus a lot more fuel.", art="⏱️", src="Hapag-Lloyd; Lloyd’s List; Reuters (2024)"),
            dict(t="step", n=4, title="The South African angle", body="Far more ships passed our coast. That’s business potential for refuelling, supplies and repairs, but only if ports can handle the demand.", art="🇿🇦"),
            dict(t="takeaway", title="The bigger lesson", body="A conflict thousands of kilometres away can change shipping times, fuel costs and prices worldwide. Global trade is one connected system. (This explainer covers 2023–2024 events.)",
                 question="Should South Africa invest more in its ports?"),
         ],
         caption="In 2024, ships on one of the world’s busiest routes started taking the long way: past Cape Town 🌍🚢 Swipe to understand why.",
         tags="#PingoDaily #BeyondBorders #Shipping #RedSea #CapeOfGoodHope #Geopolitics",
         sources=["Cape route adds ~7–14 days (Hapag-Lloyd FAQ); 7–10 days, up to 20 (Lloyd’s List); ~10 days (Reuters on Maersk, Jan 2024)", "Red Sea attacks by Houthi movement from late 2023: widely reported (Reuters, BBC, CBC)"]),

    # 10 ────────────────────────────────────────────────────────────────────────────
    dict(series="borders", slug="AfCFTA", title="AfCFTA explained",
         slides=[dict(t="fact", kicker="AFRICA & TRADE", big="One African market? That’s the idea behind <em>AfCFTA.</em>",
                      body="The African Continental Free Trade Area aims to cut tariffs and red tape between African countries. 54 of the 55 African Union states signed it, and trading officially began on 1 January 2021.",
                      foot="Today only a small share of Africa’s trade is between African countries. The goal is to grow it.", art="🌍",
                      question="What would you sell to the rest of Africa?")],
         caption="Imagine selling to Lagos, Nairobi and Cairo as easily as to Durban 🌍 That’s the dream of AfCFTA. Would you do business across Africa?",
         tags="#PingoDaily #BeyondBorders #AfCFTA #Africa #Trade #Entrepreneurship",
         sources=["Trading began 1 January 2021; all AU members except Eritrea signed: African Union; Africa Renewal (UN); EY tax news (2021)"]),

    # 11 ────────────────────────────────────────────────────────────────────────────
    dict(series="question", slug="Four_Days_or_20_Percent", title="4 days or 20% more?",
         slides=[dict(t="question", q="Would you rather work <em>four days</em> a week, or earn <em>20% more?</em>",
                      options=["4-day week, same pay 🗓️", "5 days, 20% more pay 💰"],
                      prompt="Tell us why in the comments. There’s no wrong answer, just very different lives.")],
         caption="Time or money? 🗓️💰 Pick one and defend it in the comments.",
         tags="#PingoDaily #TheDailyQuestion #WorkLife #Careers #SouthAfrica #WouldYouRather",
         sources=["Opinion question: no factual claims"]),

    # 12 ────────────────────────────────────────────────────────────────────────────
    dict(series="question", slug="School_Money_Lesson", title="What school never taught you",
         slides=[dict(t="question", q="What’s something school <em>never taught you</em> about money?",
                      options=[], chips=["Tax 🧾", "Credit scores 📊", "Budgeting 📒", "Investing 📈", "Negotiating salary 🤝"],
                      prompt="Your answer might be exactly what someone else needs to learn today.")],
         caption="We learned Pythagoras but not how tax works 😅 What money lesson do you wish school had taught you?",
         tags="#PingoDaily #TheDailyQuestion #MoneyMatters #FinancialLiteracy #SouthAfrica #Education",
         sources=["Opinion question: no factual claims"]),

    # 13 ────────────────────────────────────────────────────────────────────────────
    dict(series="opinion", slug="Voice_Notes_Call", title="Long voice notes",
         slides=[dict(t="opinion", statement="Voice notes longer than one minute should just be a <em>phone call.</em>",
                      args=["A 4-minute voice note puts all the work on the listener.", "A call is a conversation. A long voice note is a podcast nobody subscribed to.", "And yes, we know we make an app with voice notes. 😅"],
                      prompt="Agree or disagree?")],
         caption="We said what we said 🎙️ Defend your 6-minute voice notes in the comments.",
         tags="#PingoDaily #UnpopularOpinion #VoiceNotes #Relatable #SouthAfrica",
         sources=["Opinion piece: clearly labelled opinion, no factual claims"]),

    # 14 ────────────────────────────────────────────────────────────────────────────
    dict(series="opinion", slug="No_Side_Hustle", title="You don't need a side hustle",
         slides=[dict(t="opinion", statement="You don’t need a <em>side hustle</em> to be doing well.",
                      args=["Rest, skills and a good day job can matter more than a second income stream.", "Hustle culture makes ‘tired’ look like a personality.", "If you love your side hustle, keep going. Just don’t let the internet guilt you into one."],
                      prompt="Agree or disagree?")],
         caption="Hot take: not everyone needs 3 income streams to be winning 🧘🏾 Where do you stand?",
         tags="#PingoDaily #UnpopularOpinion #HustleCulture #WorkLife #Careers",
         sources=["Opinion piece: clearly labelled opinion, no factual claims"]),

    # 15 ────────────────────────────────────────────────────────────────────────────
    dict(series="unpacked", slug="Minibus_Taxi", title="The minibus taxi",
         slides=[
            dict(t="cover", title="The minibus taxi: the engine that <em>moves Mzansi</em>", deck="How an informal industry became our main public transport.", art="🚐"),
            dict(t="stat", big="80%", label="of workers who use public transport take a minibus taxi", body="Buses and trains carry the rest. For millions of people, the taxi <em>is</em> public transport.", src="Stats SA, National Household Travel Survey 2020 (80.2%)"),
            dict(t="step", n=1, title="Why taxis filled the gap", body="Apartheid planning placed many townships far from jobs. Formal transport didn’t reach people where they lived, and minibus taxis grew rapidly from the late 1980s to fill that gap.", art="🛣️"),
            dict(t="step", n=2, title="A system of its own", body="Ranks, routes, hand signals for destinations, and fares passed forward from seat to seat. The front-seat passenger often becomes the accountant.", art="🤙🏾"),
            dict(t="takeaway", title="The bigger picture", body="The industry is largely privately owned and run with little government subsidy compared to buses and rail. So when fuel prices rise, fares usually follow.",
                 question="What’s your best (or wildest) taxi story?"),
         ],
         caption="Hand signals, ranks, and the front-seat accountant 🚐🤙🏾 Swipe to understand the industry that moves Mzansi.",
         tags="#PingoDaily #MzansiUnpacked #Taxi #PublicTransport #SouthAfrica #Mzansi",
         sources=["80.2% of workers who use public transport used taxis: Stats SA, National Household Travel Survey 2020 (P0320)", "History and subsidy context: established transport-policy literature"]),

    # 16 ────────────────────────────────────────────────────────────────────────────
    dict(series="unpacked", slug="Egoli_Place_of_Gold", title="Why Joburg is eGoli",
         slides=[dict(t="timeline", kicker="MZANSI UNPACKED", title="Why is Joburg called <em>eGoli?</em>",
                      events=[("1886", "Gold is discovered on the Witwatersrand, the ‘ridge of white waters’."), ("1886", "A mining camp springs up. It becomes Johannesburg."),
                              ("Decades later", "The Witwatersrand becomes one of the richest gold fields ever found."), ("Today", "The province is called Gauteng, Sesotho for ‘place of gold’.")],
                      foot="eGoli simply means ‘place of gold’. The name stuck because the gold built the city.")],
         caption="eGoli, Gauteng, Jozi: they all point back to one discovery in 1886 ✨ Did you know Gauteng means ‘place of gold’?",
         tags="#PingoDaily #MzansiUnpacked #Johannesburg #History #Gauteng #Jozi",
         sources=["Gold discovered on the Witwatersrand, Johannesburg founded 1886: established history (SA History Online)", "Gauteng = ‘place of gold’ in Sesotho"]),

    # 17 ────────────────────────────────────────────────────────────────────────────
    dict(series="bigger", slug="Youngest_Continent", title="Africa: youngest continent",
         slides=[
            dict(t="cover", title="Africa is the world’s <em>youngest</em> continent.", deck="What that could mean for the next 30 years.", art="🌍"),
            dict(t="bars", kicker="MEDIAN AGE", title="Half the population is younger than…",
                 bars=[("Africa", 19, "≈ 19", ""), ("World", 31, "≈ 31", ""), ("Europe", 43, "≈ 43", "")],
                 body="<b>Median age</b> is the middle point: half the people are younger, half are older.",
                 note="Source: UN World Population Prospects 2024, via Pew Research Center (2026)."),
            dict(t="step", n=1, title="The opportunity", body="A large young workforce can power decades of growth, if there are enough jobs, skills and infrastructure. Economists call this the <b>demographic dividend</b>.", art="🚀"),
            dict(t="step", n=2, title="The challenge", body="Without enough jobs, a young population can mean high unemployment. Education, internet access, energy and room for entrepreneurs make the difference.", art="🧩"),
            dict(t="takeaway", title="The bottom line", body="Where young Africans get the chance to build, learn and trade, the whole continent benefits. The next big ideas could easily come from here.",
                 question="What should Africa’s young people be building?"),
         ],
         caption="The median African is about 19. The median European is about 43 🌍 Swipe for why that could shape the century.",
         tags="#PingoDaily #TheBiggerPicture #Africa #Youth #Economy #Future",
         sources=["Median ages (Africa ~19, world ~31, Europe ~43): UN World Population Prospects 2024, via Pew Research Center, ‘5 facts about Africa’s population growth’ (May 2026)"]),

    # 18 ────────────────────────────────────────────────────────────────────────────
    dict(series="how", slug="Solar_Panel", title="How a solar panel works",
         slides=[dict(t="flow", kicker="HOW THINGS WORK", title="How sunlight becomes <em>electricity</em>",
                      nodes=[("☀️", "Sunlight hits the panel", "Light carries energy in tiny packets called photons."), ("🔲", "Silicon cells react", "Photons knock electrons loose, creating a flow: direct current (DC)."),
                             ("🔄", "The inverter converts it", "Your home runs on alternating current (AC) at about 230 V. The inverter turns DC into AC."),
                             ("🔋", "Batteries store the extra", "Spare power charges a battery for the evening."), ("🔌", "Your plugs come alive", "Kettle, fridge, Wi-Fi. Cloudy days still work, just with less output.")],
                      foot="This is called the photovoltaic effect: ‘photo’ = light, ‘voltaic’ = electricity.")],
         caption="Rooftop solar is everywhere in Mzansi now ☀️ Here’s what’s actually happening up there.",
         tags="#PingoDaily #HowThingsWork #Solar #RenewableEnergy #Science #SouthAfrica",
         sources=["Photovoltaic effect, DC→AC inversion, SA mains ~230 V AC: established physics and SA electrical standards"]),

    # 19 ────────────────────────────────────────────────────────────────────────────
    dict(series="explains", slug="Why_The_Rand_Moves", title="Why the rand moves",
         slides=[dict(t="factors", kicker="PINGO EXPLAINS", title="Why does the <em>rand</em> keep going up and down?",
                      items=[("⛏️", "Commodity prices", "SA exports gold, platinum and coal. When their prices rise, demand for rands tends to rise."),
                             ("🏦", "Interest rates", "Higher rates can attract investors looking for better returns."),
                             ("🌐", "Global mood", "When investors get nervous, they often sell ‘riskier’ currencies like the rand and buy the US dollar."),
                             ("📰", "Local news", "Policy, politics, electricity supply and growth all shape confidence in SA.")],
                      foot="A weaker rand makes imports like fuel and phones more expensive. A stronger rand does the opposite.")],
         caption="The rand isn’t moody, it’s reacting 📉📈 Four forces behind every ‘rand slips’ headline.",
         tags="#PingoDaily #PingoExplains #Rand #Economics #MoneyMatters #SouthAfrica",
         sources=["General drivers of emerging-market exchange rates: established economics (SARB education material)"]),

    # 20 ────────────────────────────────────────────────────────────────────────────
    dict(series="dyk", slug="Karoo_Telescopes", title="Telescopes in the Karoo",
         slides=[dict(t="fact", kicker="SPACE", big="Some of the world’s most powerful telescopes are in the <em>Northern Cape.</em>",
                      body="<b>SALT</b> near Sutherland uses 91 hexagonal mirrors forming an 11 m array, the largest single optical telescope in the southern hemisphere. <b>MeerKAT</b> has 64 radio dishes in the Karoo and will become part of the Square Kilometre Array (SKA).",
                      foot="Why there? Dark skies, dry air and very little radio interference.", art="🔭")],
         caption="Mzansi is a space nation 🔭✨ The Karoo’s skies are so clear that astronomers from around the world use our telescopes.",
         tags="#PingoDaily #DidYouKnow #Space #Astronomy #MeerKAT #SALT",
         sources=["SALT: 91 hexagonal mirrors, 11 m array, largest single optical telescope in the southern hemisphere: SAAO", "MeerKAT: 64 dishes in the Karoo, SKA precursor: SARAO / MeerKAT documentation"]),

    # 21 ────────────────────────────────────────────────────────────────────────────
    dict(series="tech", slug="Battery_Myths", title="Phone battery myths",
         slides=[dict(t="myth", kicker="MYTH VS FACT",
                      pairs=[("Let your phone die completely before charging it.", "Lithium-ion batteries prefer partial top-ups. Running them to 0% often wears them out faster."),
                             ("Charging overnight ruins your battery.", "Phones stop charging at 100%, and many have ‘optimised charging’. Heat is the real enemy: don’t charge under your pillow.")],
                      foot="Keep it cool, top up when you can, and your battery will thank you. 🔋")],
         caption="Still waiting for 0% before you charge? You can stop 😅🔋 Two battery myths, busted.",
         tags="#PingoDaily #TechRadar #MythVsFact #PhoneTips #Battery #Tech",
         sources=["Lithium-ion battery care (partial charges, heat): manufacturer guidance (e.g. Apple, Samsung battery support pages)"]),
]
