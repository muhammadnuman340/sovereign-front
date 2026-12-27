#!/usr/bin/env python3
"""Enriches all 5 real-world Sovereign Front scenarios with Living Atlas metadata:
- era_summary & historical_wars in scenario.json
- ruler & bio for every empire/nation in scenario.json
- 5 additional era-authentic events each in world_1936, europe_1936, americas_1861,
  and east_asia_1860 (raising all 5 real-world maps to 15 events each, matching
  gunpowder_empires_1526).
Safe and idempotent; does NOT touch provinces.json, PNGs, or default scenario.
"""
import json
from pathlib import Path

ROOT = Path("/home/antigravity/scenarios")

LORE = {
    "world_1936": {
        "era_summary": "1936: Ten global blocs stand at the brink of industrialized total war across every ocean, canal, and continent.",
        "historical_wars": [
            {"name": "Second Sino-Japanese Conflict", "dates": "1931–1945", "sides": "Empire of Japan vs Republic of China", "summary": "Expansion in Manchuria and northern China ignites a continental struggle draining both empires."},
            {"name": "European Balance Crisis", "dates": "1935–1939", "sides": "Axis Europe vs Britain & France", "summary": "Rearmament across Central Europe shatters the interwar order as naval treaties expire."},
            {"name": "Imperial Lifeline Competition", "dates": "1936+", "sides": "Britain, France, Soviet Union & Japan", "summary": "Control of Suez, Panama, Singapore, and Pacific lanes decides which industry survives blockade."},
        ],
        "nations": {
            "usa": ("Franklin D. Roosevelt", "Industrial titan spanning two oceans with unmatched factories and growing naval reach."),
            "britain": ("Stanley Baldwin", "Global maritime empire linking Canada, Egypt, India, Singapore, Australia, and the Home Isles."),
            "france": ("Albert Lebrun", "Continental republic backed by North African colonies, Madagascar, and Indochina."),
            "germany": ("Reich Chancellery", "Heavily mechanized Central European bloc eyeing rapid armored breakthroughs across Europe."),
            "soviet": ("Joseph Stalin", "Vast Eurasian heartland possessing deep manpower reserves, winter terrain, and heavy industry."),
            "japan": ("Emperor Hirohito", "Pacific naval power leveraging island bases, Korea, and Manchuria against China."),
            "china": ("Chiang Kai-shek", "Populous republic defending river basins and mountain passes against invasion."),
            "brazil": ("Getulio Vargas", "South American powerhouse uniting the Andes, Amazon, and Atlantic coast."),
            "mexico": ("Lazaro Cardenas", "Strategic bridge connecting the Gulf, Caribbean islands, and Panama."),
            "middle_east": ("Ankara Pact", "Non-aligned coalition stretching across Anatolia, Persia, Africa, and Southeast Asia."),
        },
        "extra_events": [
            {"id": "suez_convoy_surge", "title": "Suez Transit Bottleneck", "description": "Merchant steamers queue outside Port Said as imperial planners debate convoy escorts and tolls.", "triggers": {"min_turn": 4, "random_chance": 0.45, "once_per_campaign": True}, "choices": [{"label": "Escort Imperial Freight", "flavor": "Keep trade flowing smoothly.", "effects": {"treasury": 110, "stability": 0.03}}, {"label": "Raise Canal Duties", "flavor": "Max immediate revenue.", "effects": {"treasury": 165, "relations_delta": -10}}]},
            {"id": "radar_coastal_chain", "title": "Coastal Radar Stations", "description": "Engineers propose linked early-warning towers along exposed industrial coastlines.", "triggers": {"min_turn": 5, "random_chance": 0.45, "once_per_campaign": True}, "choices": [{"label": "Fund Radar Network", "flavor": "Advance air defense research.", "effects": {"treasury": -75, "research_progress": 28}}, {"label": "Expand Militia Posts", "flavor": "Cheaper manpower boost.", "effects": {"manpower": 3000, "stability": 0.02}}]},
            {"id": "global_wheat_harvest", "title": "Transcontinental Bumper Harvest", "description": "Record harvests across the Great Plains, Ukraine, and Pampas ease rationing worries.", "triggers": {"min_turn": 3, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Stockpile War Reserves", "flavor": "Lower exhaustion and lift morale.", "effects": {"war_exhaustion": -0.05, "stability": 0.04}}, {"label": "Export Surplus Grain", "flavor": "Fill the treasury.", "effects": {"treasury": 145}}]},
            {"id": "merchant_submarine_scare", "title": "Commerce Raiders Reported", "description": "Unidentified hulls strike isolated freighters in mid-ocean shipping lanes.", "triggers": {"min_turn": 6, "at_war": True, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Adopt Convoy System", "flavor": "Steady supply with small cost.", "effects": {"treasury": -60, "war_exhaustion": -0.03, "research_progress": 12}}, {"label": "Press Unescorted Sailings", "flavor": "Preserve silver at morale cost.", "effects": {"treasury": 75, "stability": -0.03}}]},
            {"id": "synthetic_fuel_breakthrough", "title": "Synthetic Fuel Plant", "description": "Chemists convert coal reserves into aviation spirit, reducing dependence on sea-borne oil.", "triggers": {"min_turn": 7, "random_chance": 0.45, "once_per_campaign": True}, "choices": [{"label": "Build Full Refinery", "flavor": "Major research leap.", "effects": {"treasury": -90, "research_progress": 32}}, {"label": "Pilot Testing Only", "flavor": "Modest gain, low expense.", "effects": {"treasury": -30, "research_progress": 14}}]},
        ],
    },
    "europe_1936": {
        "era_summary": "January 1936: Europe fractures between Atlantic democracies, revisionist empires, Balkan flashpoints, and the Soviet giant.",
        "historical_wars": [
            {"name": "Adriatic & Balkan Crisis", "dates": "1935–1936", "sides": "Kingdom of Italy vs Balkan Entente", "summary": "Rival ambitions along Dalmatia and the Aegean spill into open frontier conflict."},
            {"name": "Spanish Civil Tensions", "dates": "1936", "sides": "Iberian Factions", "summary": "Deep political divisions turn Madrid and Barcelona into strategic wildcards."},
            {"name": "Eastern Frontier Truce", "dates": "1934–1939", "sides": "Germany, Poland & Soviet Union", "summary": "Fragile non-aggression pacts buy time for frantic armor and fortress construction."},
        ],
        "nations": {
            "britain": ("Stanley Baldwin", "Island naval power shielding the Channel and guiding Atlantic diplomacy."),
            "france": ("Albert Lebrun", "Guardian of the western front anchored by fortified eastern borders and Mediterranean ports."),
            "germany": ("Reich Chancellery", "Dense industrial heartland driving rapid mechanization between the Rhine and Oder."),
            "italy": ("Benito Mussolini", "Mediterranean peninsula locked in battle across the Adriatic and North Africa."),
            "soviet": ("Joseph Stalin", "Massive eastern titan with boundless manpower and strategic depth."),
            "poland": ("Ignacy Moscicki", "Resolute buffer republic balancing between Berlin and Moscow."),
            "spain": ("Manuel Azana", "Iberian republic guarding the Strait of Gibraltar and Atlantic approaches."),
            "turkey": ("Mustafa Kemal Ataturk", "Modernizing Anatolian republic controlling the Turkish Straits."),
            "balkans": ("Regency Council", "Mountainous coalition defending Belgrade, Sofia, and Athens against expansion."),
            "nordics": ("Northern Council", "Resource-rich Scandinavian bloc exporting iron ore across the Baltic."),
        },
        "extra_events": [
            {"id": "maginot_modernization", "title": "Frontier Casemate Upgrades", "description": "Engineers reinforce concrete bunkers and underground rail corridors along the border.", "triggers": {"min_turn": 2, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Pour Concrete Lines", "flavor": "Lift stability and research.", "effects": {"treasury": -70, "research_progress": 20, "stability": 0.03}}, {"label": "Invest in Mobile Guns", "flavor": "Spawn capital artillery.", "effects": {"treasury": -95, "spawn_regiment": "artillery"}}]},
            {"id": "rhineland_diplomacy", "title": "Geneva Security Memorandum", "description": "Ambassadors seek fresh guarantees over demilitarized rail junctions and river crossings.", "triggers": {"min_turn": 3, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Endorse Guarantees", "flavor": "Boost relations and calm.", "effects": {"relations_delta": 14, "stability": 0.04}}, {"label": "Reject Foreign Limits", "flavor": "Assert sovereignty and rally reserves.", "effects": {"manpower": 3000, "relations_delta": -14}}]},
            {"id": "baltic_iron_contract", "title": "Baltic Ore Shipments", "description": "Smelters bid fiercely for high-grade winter iron ore moving through northern ports.", "triggers": {"min_turn": 4, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Secure Exclusive Charter", "flavor": "Advance heavy industry.", "effects": {"treasury": -60, "research_progress": 26}}, {"label": "Tax Transit Freight", "flavor": "Direct cash windfall.", "effects": {"treasury": 135}}]},
            {"id": "radio_propaganda_wave", "title": "Continental Broadcast War", "description": "Shortwave towers trade speeches across borders as citizens tune in every evening.", "triggers": {"min_turn": 5, "min_war_exhaustion": 0.04, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Broadcast Unity Appeal", "flavor": "Cut war exhaustion sharply.", "effects": {"treasury": -50, "war_exhaustion": -0.07, "stability": 0.05}}, {"label": "Fund Recruitment Drive", "flavor": "Bring in fresh volunteers.", "effects": {"manpower": 3600, "war_exhaustion": 0.02}}]},
            {"id": "alpine_rail_tunnel", "title": "Alpine Supply Tunnel", "description": "Blasting crews complete a reinforced winter railway linking interior depots to the front.", "triggers": {"min_turn": 6, "random_chance": 0.45, "once_per_campaign": True}, "choices": [{"label": "Open Military Track", "flavor": "Steady morale and science.", "effects": {"treasury": -55, "research_progress": 18, "stability": 0.04}}, {"label": "Sell Freight Slots", "flavor": "Raise treasury funds.", "effects": {"treasury": 125}}]},
        ],
    },
    "americas_1861": {
        "era_summary": "April 1861: Fort Sumter ignites a continental reckoning across the Union, Confederacy, Mexico, Canada, the Caribbean, and South America.",
        "historical_wars": [
            {"name": "American Civil War", "dates": "1861–1865", "sides": "United States vs Confederate States", "summary": "Industrial railroads, ironclads, and entrenched rifle corps collide from Virginia to the Mississippi."},
            {"name": "Gulf & Antilles Flashpoint", "dates": "1861", "sides": "Mexican Republic vs Antilles Captaincy", "summary": "Blockade runners and rival fleets contest the Gulf of Mexico and Caribbean straits."},
            {"name": "Granadine & Andean Rivalry", "dates": "1860–1863", "sides": "Granadine Confed. vs Venezuela & Peru", "summary": "Mountain passes and Pacific ports shape South American trade and alliances."},
        ],
        "nations": {
            "union": ("Abraham Lincoln", "Industrial northern giant spanning coast-to-coast with railroads, shipyards, and deep manpower."),
            "csa": ("Jefferson Davis", "Agrarian southern confederacy fighting fiercely behind rivers and veteran cavalry."),
            "canada": ("Governor-General", "Vast British North American dominion anchored by Halifax, Quebec, and the St. Lawrence."),
            "mexico": ("Benito Juarez", "Resilient republic defending its Gulf ports and northern deserts against foreign pressure."),
            "brazil": ("Emperor Pedro II", "Stable South American empire commanding the Atlantic coast and vast interior."),
            "colombia": ("Granadine Senate", "Crossroads republic linking the Caribbean, Pacific, and Isthmus of Panama."),
            "venezuela": ("Caracas Federalists", "Coastal federation guarding the Orinoco delta and Guianas."),
            "peru": ("Ramon Castilla", "Andean republic rich in silver and Pacific maritime routes."),
            "caribbean": ("Captain-General", "Fortified island chain controlling Havana, Jamaica, Hispaniola, and the Lesser Antilles."),
            "central_am": ("Isthmian Council", "Mountainous union spanning Belize, Guatemala, Nicaragua, and the narrow transit lands."),
        },
        "extra_events": [
            {"id": "telegraph_corps_act", "title": "Field Telegraph Network", "description": "Mobile wire wagons link corps headquarters across hundreds of miles of rail and dirt road.", "triggers": {"min_turn": 2, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Wire Every Corps", "flavor": "Major doctrine progress.", "effects": {"treasury": -60, "research_progress": 26}}, {"label": "Contract Private Lines", "flavor": "Small bonus, save cash.", "effects": {"treasury": 75, "research_progress": 8}}]},
            {"id": "river_gunboats", "title": "Timberclad River Squadron", "description": "Flat-bottomed armored gunboats clear fortified bends and threaten coastal supply depots.", "triggers": {"min_turn": 4, "at_war": True, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Commission Gunboats", "flavor": "Boost naval knowledge and morale.", "effects": {"treasury": -75, "research_progress": 22, "stability": 0.03}}, {"label": "Fortify Shore Batteries", "flavor": "Spawn rifled artillery.", "effects": {"treasury": -85, "spawn_regiment": "artillery"}}]},
            {"id": "emancipation_dispatch", "title": "Grand Civic Proclamation", "description": "A sweeping moral decree reshapes international diplomacy and energizes domestic volunteers.", "triggers": {"min_turn": 5, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Issue Full Decree", "flavor": "Strong morale and volunteers.", "effects": {"manpower": 3800, "stability": 0.05, "war_exhaustion": -0.04}}, {"label": "Preserve Compromise", "flavor": "Steady treasury and ties.", "effects": {"treasury": 115, "relations_delta": 10}}]},
            {"id": "coffee_silver_boom", "title": "Atlantic Export Boom", "description": "Steamboats depart packed with coffee, wheat, timber, and silver bullion for overseas ports.", "triggers": {"min_turn": 3, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Levy Port Duties", "flavor": "Big treasury boost.", "effects": {"treasury": 150}}, {"label": "Subsidize Merchant Docks", "flavor": "Research and goodwill.", "effects": {"treasury": 40, "research_progress": 18, "relations_delta": 8}}]},
            {"id": "winter_quarters_shortage", "title": "Supply Train Mud Crisis", "description": "Heavy seasonal rains mire supply wagons along unpaved roads, testing camp discipline.", "triggers": {"min_turn": 6, "min_war_exhaustion": 0.05, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Build Corduroy Roads", "flavor": "Ease exhaustion and hold morale.", "effects": {"treasury": -65, "war_exhaustion": -0.06, "stability": 0.04}}, {"label": "Forage Locally", "flavor": "Save funds with minor unrest.", "effects": {"treasury": 60, "stability": -0.04}}]},
        ],
    },
    "east_asia_1860": {
        "era_summary": "April 1860: Steam frigates, imperial banners, and revolutionary armies reshape East Asia from Calcutta to Edo.",
        "historical_wars": [
            {"name": "Taiping Rebellion", "dates": "1850–1864", "sides": "Qing Dynasty vs Taiping Heavenly Kingdom", "summary": "Massive armies clash across the Yangtze valley in one of the largest civil wars in history."},
            {"name": "Second Opium War", "dates": "1856–1860", "sides": "British Raj & Allies vs Qing Dynasty", "summary": "Steam gunboats push toward Peking forcing dramatic treaty concessions."},
            {"name": "Bakumatsu Opening", "dates": "1853–1868", "sides": "Tokugawa Japan & Foreign Powers", "summary": "Samurai domains rapidly modernize ships, rifles, and coastal forts."},
        ],
        "nations": {
            "japan": ("Tokugawa Shogunate", "Island power poised for dramatic industrial and naval modernization."),
            "qing": ("Emperor Xianfeng", "Ancient continental empire fighting simultaneously on northern and Yangtze fronts."),
            "taiping": ("Hong Xiuquan", "Zealous revolutionary state centered at Nanking across China's richest valleys."),
            "joseon": ("King Cheoljong", "Mountainous Korean kingdom guarding the Yellow Sea and Manchurian border."),
            "russia_fe": ("Eastern Governor", "Frontier empire expanding rails and ports toward Vladivostok and the Pacific."),
            "raj": ("British Viceroy", "Steam-powered imperial administration radiating from Calcutta across Asia's seas."),
            "siam": ("King Mongkut", "Diplomatic Southeast Asian kingdom skillfully navigating rival empires."),
            "dainam": ("Emperor Tu Duc", "Coastal realm defending Hue, Tonkin, and the Mekong delta."),
            "philippines": ("Manila Captaincy", "Archipelago bastion astride the South China Sea galleon routes."),
            "indies": ("Batavia Council", "Sprawling maritime spice archipelago spanning Sumatra, Java, and Borneo."),
        },
        "extra_events": [
            {"id": "modern_arsenal_foundry", "title": "Steam Rifle Arsenal", "description": "Foreign machinists offer lathes and rifling presses to equip bannermen with modern arms.", "triggers": {"min_turn": 2, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Construct Arsenal", "flavor": "Jumpstart military research.", "effects": {"treasury": -75, "research_progress": 28}}, {"label": "Buy Imported Rifles", "flavor": "Immediate capital infantry.", "effects": {"treasury": -65, "spawn_regiment": "infantry"}}]},
            {"id": "tea_silk_caravan", "title": "Tea & Porcelain Fleet", "description": "Fast clippers clear coastal customs carrying prized tea chests and silk bales.", "triggers": {"min_turn": 3, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Collect Port Tariffs", "flavor": "Major silver windfall.", "effects": {"treasury": 155}}, {"label": "Protect Merchant Guilds", "flavor": "Lift stability and goodwill.", "effects": {"treasury": 60, "stability": 0.05, "relations_delta": 10}}]},
            {"id": "coastal_battery_reform", "title": "Harbor Chain & Batteries", "description": "Commanders fortify narrow river mouths with masonry redoubts and heavy iron cannon.", "triggers": {"min_turn": 4, "at_war": True, "random_chance": 0.50, "once_per_campaign": True}, "choices": [{"label": "Mount Siege Guns", "flavor": "Deploy artillery at the capital.", "effects": {"treasury": -90, "spawn_regiment": "artillery"}}, {"label": "Train Gunner Schools", "flavor": "Boost science steadily.", "effects": {"treasury": -40, "research_progress": 22}}]},
            {"id": "diplomatic_embassy_ship", "title": "Oceanic Embassy Mission", "description": "Envoys board a steam frigate to negotiate treaties and study foreign shipyards.", "triggers": {"min_turn": 5, "random_chance": 0.45, "once_per_campaign": True}, "choices": [{"label": "Dispatch Scholars", "flavor": "Boost research and relations.", "effects": {"treasury": -55, "research_progress": 24, "relations_delta": 12}}, {"label": "Keep Court Focused", "flavor": "Conserve funds and boost reserves.", "effects": {"manpower": 2500, "stability": 0.03}}]},
            {"id": "monsoon_rice_relief", "title": "Monsoon Granary Relief", "description": "Timely grain shipments stabilize river prefectures strained by war and flood.", "triggers": {"min_turn": 6, "min_war_exhaustion": 0.05, "random_chance": 0.55, "once_per_campaign": True}, "choices": [{"label": "Open Imperial Granaries", "flavor": "Cut war exhaustion significantly.", "effects": {"treasury": -60, "war_exhaustion": -0.07, "stability": 0.06}}, {"label": "Enforce Requisitions", "flavor": "Fill coffers at morale cost.", "effects": {"treasury": 95, "stability": -0.04}}]},
        ],
    },
    "gunpowder_empires_1526": {
        "era_summary": "April 1526: Cannon, matchlocks, and grand imperial courts dominate the crossroads from Vienna and Constantinople to Delhi and Goa.",
        "historical_wars": [
            {"name": "Ottoman-Habsburg War", "dates": "1526–1533", "sides": "Ottoman Empire vs Habsburg Archduchy", "summary": "Suleiman's armies march up the Danube toward Mohacs, Buda, and Vienna."},
            {"name": "Mughal Conquest of Hindustan", "dates": "1526–1527", "sides": "Mughal Empire vs Rajput Confederacy", "summary": "Babur's wagon-fort artillery and tulughma cavalry clash with Rajput valor at Panipat and Khanwa."},
            {"name": "Red Sea & Indian Ocean War", "dates": "1509–1538", "sides": "Cairo Sultanate vs Estado da India", "summary": "War galleys and fortified spice ports struggle over Hormuz, Diu, and Goa."},
        ],
        "nations": {
            "ottoman": ("Suleiman the Magnificent", "Imperial zenith stretching from Hungary and Anatolia to Syria and Egypt."),
            "habsburg": ("Archduke Ferdinand", "Central European bastion defending Vienna and the Danube frontier."),
            "venice": ("Doge Andrea Gritti", "Maritime republic uniting Adriatic fleets, Crete, and Cyprus trade."),
            "safavid": ("Shah Tahmasp I", "Silk-rich Persian empire balancing Ottoman pressure and eastern horizons."),
            "mamluk": ("Sultan's Divan", "Ancient seat of Cairo and Alexandria contesting Red Sea spice lanes."),
            "mughal": ("Emperor Babur", "Fast-striking gunpowder dynasty carving an empire across Kabul, Lahore, and Delhi."),
            "rajput": ("Rana Sanga", "Proud warrior confederacy defending Chittor and the desert strongholds."),
            "deccan": ("Deccan Sultans", "Wealthy plateau states commanding Golconda, Bijapur, and fierce artillery."),
            "vijayanagara": ("Krishnadevaraya", "Golden southern empire dominating Hampi, Malabar, and Coromandel ports."),
            "portugal": ("Viceroy of Goa", "Oceanic trading empire fortified across Hormuz, Diu, Goa, and Malacca."),
        },
        "extra_events": [],
    },
}


def enrich_scenario(slug: str, data: dict) -> None:
    s_dir = ROOT / slug
    scen_path = s_dir / "scenario.json"
    ev_path = s_dir / "data" / "events.json"

    scen = json.loads(scen_path.read_text(encoding="utf-8"))
    scen["era_summary"] = data["era_summary"]
    scen["historical_wars"] = data["historical_wars"]
    for nat in scen.get("nations", []):
        nid = nat.get("id", "")
        if nid in data["nations"]:
            ruler, bio = data["nations"][nid]
            nat["ruler"] = ruler
            nat["bio"] = bio
    scen_path.write_text(json.dumps(scen, indent=2) + "\n", encoding="utf-8")

    ev_added = 0
    if data["extra_events"] and ev_path.exists():
        ev_doc = json.loads(ev_path.read_text(encoding="utf-8"))
        evs = ev_doc.get("events", [])
        existing_ids = {e.get("id") for e in evs}
        for ne in data["extra_events"]:
            if ne["id"] not in existing_ids:
                evs.append(ne)
                existing_ids.add(ne["id"])
                ev_added += 1
        ev_doc["events"] = evs
        ev_path.write_text(json.dumps(ev_doc, indent=2) + "\n", encoding="utf-8")
        total_evs = len(evs)
    else:
        ev_doc = json.loads(ev_path.read_text(encoding="utf-8")) if ev_path.exists() else {}
        total_evs = len(ev_doc.get("events", []))

    print(f"[OK] {slug}: era_summary + {len(data['historical_wars'])} historical_wars + {len(data['nations'])} rulers/bios | events={total_evs} (+{ev_added})")


def main() -> None:
    for slug, info in LORE.items():
        enrich_scenario(slug, info)
    print("ALL_ATLAS_LORE_ENRICHED")


if __name__ == "__main__":
    main()
