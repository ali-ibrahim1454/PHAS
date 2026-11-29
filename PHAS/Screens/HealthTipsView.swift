import SwiftUI

// MARK: - Health Tips Module
// Simple, static educational content - no sensors needed
// Great for viva: shows health literacy feature of the app

struct HealthTipsView: View {
    
    @State private var selectedCategory = 0
    @State private var searchText = ""
    @State private var savedTips: Set<UUID> = []
    @State private var showFavourites = false
    
    let categories = ["All", "Activity", "Sleep", "Nutrition", "Mental"]
    
    var filteredTips: [HealthTip] {
        let pool = showFavourites
        ? HealthTip.allTips.filter { savedTips.contains($0.id) }
        : (selectedCategory == 0 ? HealthTip.allTips : HealthTip.allTips.filter { $0.category == categories[selectedCategory] })
        if searchText.isEmpty { return pool }
        return pool.filter {
            $0.title.localizedCaseInsensitiveContains(searchText) ||
            $0.body.localizedCaseInsensitiveContains(searchText)
        }
    }
    
    var body: some View {
        ZStack {
            Color.phNavy.ignoresSafeArea()
            VStack(spacing: 0) {
                
                // ── Header ────────────────────────────────
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Health Tips")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text("Evidence-based wellness guidance")
                            .font(.system(size: 13))
                            .foregroundColor(.phTextMuted)
                    }
                    Spacer()
                    // Favourites toggle button
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            showFavourites.toggle()
                            if showFavourites { selectedCategory = 0 }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: showFavourites ? "bookmark.fill" : "bookmark")
                                .font(.system(size: 14))
                            if savedTips.count > 0 {
                                Text("\(savedTips.count)")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                        }
                        .foregroundColor(showFavourites ? .phAmber : .phTextDim)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(showFavourites ? Color.phAmber.opacity(0.15) : Color.white.opacity(0.06))
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10)
                            .stroke(showFavourites ? Color.phAmber.opacity(0.4) : Color.phCardBorder, lineWidth: 0.5))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 14)
                
                // ── Search ────────────────────────────────
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundColor(.phTextMuted)
                    TextField("Search tips...", text: $searchText)
                        .font(.system(size: 14))
                        .foregroundColor(.white)
                        .tint(.phBlue)
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Color.white.opacity(0.05))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.phCardBorder, lineWidth: 0.5))
                .cornerRadius(12)
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
                
                // ── Category Tabs (hidden in favourites mode) ─────────────
                if !showFavourites {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(categories.enumerated()), id: \.offset) { i, cat in
                                Button {
                                    withAnimation(.spring(response: 0.3)) { selectedCategory = i }
                                } label: {
                                    Text(cat)
                                        .font(.system(size: 13, weight: selectedCategory == i ? .semibold : .regular))
                                        .foregroundColor(selectedCategory == i ? .white : .phTextDim)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 8)
                                        .background(selectedCategory == i ? Color.phBlue.opacity(0.4) : Color.white.opacity(0.05))
                                        .cornerRadius(20)
                                        .overlay(Capsule().stroke(selectedCategory == i ? Color.phBlue.opacity(0.6) : Color.phCardBorder, lineWidth: 0.5))
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        .padding(.horizontal, 20)
                    }
                    .padding(.bottom, 16)
                } else {
                    // Favourites header label
                    HStack(spacing: 6) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 11))
                            .foregroundColor(.phAmber)
                        Text("Saved Tips (\(savedTips.count))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.phAmber)
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                }
                
                // ── Tips List ─────────────────────────────
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 12) {
                        if filteredTips.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: showFavourites ? "bookmark" : "magnifyingglass")
                                    .font(.system(size: 36))
                                    .foregroundColor(.phTextDim)
                                
                                Text(showFavourites ? "No saved tips yet" : "No tips found")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.phTextMuted)
                                
                                if showFavourites {
                                    Text("Tap the bookmark icon on any tip to save it here")
                                        .font(.system(size: 13))
                                        .foregroundColor(.phTextDim)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 40)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                            
                        } else {
                            ForEach(filteredTips) { tip in
                                TipCard(tip: tip, isSaved: savedTips.contains(tip.id)) {
                                    if savedTips.contains(tip.id) {
                                        savedTips.remove(tip.id)
                                    } else {
                                        savedTips.insert(tip.id)
                                    }
                                }
                            }
                        }
                        Spacer().frame(height: 100)
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
    }
    
    
    // MARK: - Tip Card
    struct TipCard: View {
        let tip: HealthTip
        let isSaved: Bool
        let onSave: () -> Void
        @State private var expanded = false
        
        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                // Header row
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(tip.color.opacity(0.15))
                            .frame(width: 44, height: 44)
                        Image(systemName: tip.icon)
                            .font(.system(size: 18))
                            .foregroundColor(tip.color)
                    }
                    
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(tip.category)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(tip.color)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(tip.color.opacity(0.12))
                                .clipShape(Capsule())
                            
                            Spacer()
                            
                            Button(action: onSave) {
                                Image(systemName: isSaved ? "bookmark.fill" : "bookmark")
                                    .font(.system(size: 14))
                                    .foregroundColor(isSaved ? .phAmber : .phTextDim)
                            }
                        }
                        Text(tip.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                    }
                }
                .padding(14)
                
                // Body
                Text(tip.body)
                    .font(.system(size: 13))
                    .foregroundColor(.phTextMuted)
                    .lineSpacing(3)
                    .lineLimit(expanded ? nil : 2)
                    .padding(.horizontal, 14)
                    .padding(.bottom, expanded ? 4 : 0)
                
                // Show more / Science fact
                HStack {
                    Button {
                        withAnimation(.spring(response: 0.3)) { expanded.toggle() }
                    } label: {
                        Text(expanded ? "Show less" : "Read more")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(.phBlue)
                    }
                    
                    if expanded && !tip.scienceFact.isEmpty {
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: "flask.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.phTeal)
                            Text(tip.scienceFact)
                                .font(.system(size: 10))
                                .foregroundColor(.phTeal)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: 180, alignment: .trailing)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 14)
            }
            .background(Color.phCardBG)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.phCardBorder, lineWidth: 0.5))
            .cornerRadius(16)
        }
    }
    
    // MARK: - Health Tip Model
    struct HealthTip: Identifiable {
        let id = UUID()
        let category: String
        let icon: String
        let title: String
        let body: String
        let scienceFact: String
        var color: Color {
            switch category {
            case "Activity":   return .phBlue
            case "Sleep":      return .phPurple
            case "Nutrition":  return .phGreen
            case "Mental":     return .phAmber
            default:           return .phTeal
            }
        }
        
        static let allTips: [HealthTip] = [
            // Activity
            HealthTip(category: "Activity", icon: "figure.walk",
                      title: "10,000 Steps Daily",
                      body: "Walking 10,000 steps a day is linked to lower risk of heart disease, diabetes, and obesity. Use your iPhone's built-in pedometer to track progress automatically throughout the day.",
                      scienceFact: "Reduces all-cause mortality by 15%"),
            
            HealthTip(category: "Activity", icon: "timer",
                      title: "Break Sedentary Time Every Hour",
                      body: "Sitting for more than 60 minutes continuously increases cardiovascular risk. Set an hourly reminder to stand, stretch, or take a 2-minute walk. Even micro-breaks significantly improve metabolic health.",
                      scienceFact: "Hourly breaks cut diabetes risk by 30%"),
            
            HealthTip(category: "Activity", icon: "figure.run",
                      title: "150 Minutes of Moderate Activity Weekly",
                      body: "WHO recommends at least 150 minutes of moderate-intensity aerobic activity per week. This can be split into 30-minute sessions five days a week. Brisk walking fully counts.",
                      scienceFact: "Lowers depression risk by 26%"),
            
            // Sleep
            HealthTip(category: "Sleep", icon: "moon.stars.fill",
                      title: "7–9 Hours is the Target",
                      body: "Adults need 7 to 9 hours of sleep for optimal cognitive function, immune health, and emotional regulation. Consistently sleeping less than 6 hours is linked to increased risk of obesity, diabetes, and cardiovascular disease.",
                      scienceFact: "Under 6h sleep triples cold infection risk"),
            
            HealthTip(category: "Sleep", icon: "iphone.slash",
                      title: "No Screens 1 Hour Before Bed",
                      body: "Blue light from smartphone and tablet screens suppresses melatonin production, delaying sleep onset by up to 90 minutes. Use Night Shift mode or switch to reading if avoiding screens entirely isn't possible.",
                      scienceFact: "Blue light delays melatonin by up to 3 hours"),
            
            HealthTip(category: "Sleep", icon: "thermometer.medium",
                      title: "Keep Your Room Cool",
                      body: "The ideal sleep temperature is 16–19°C (60–67°F). Your body temperature naturally drops during sleep, and a cool room facilitates this process, leading to deeper, more restorative sleep stages.",
                      scienceFact: "Core temp must drop 1°C to initiate sleep"),
            
            HealthTip(category: "Sleep", icon: "clock.fill",
                      title: "Consistent Sleep Schedule",
                      body: "Going to bed and waking at the same time every day — even weekends — regulates your circadian rhythm. Irregular sleep schedules are linked to metabolic syndrome and mood disorders.",
                      scienceFact: "Irregular sleep raises obesity risk by 27%"),
            
            // Nutrition
            HealthTip(category: "Nutrition", icon: "drop.fill",
                      title: "Drink 8 Glasses of Water Daily",
                      body: "Hydration affects energy levels, cognitive performance, and physical endurance. Drink water first thing in the morning and carry a bottle throughout the day. Thirst is often a late indicator of dehydration.",
                      scienceFact: "2% dehydration reduces cognitive performance 20%"),
            
            HealthTip(category: "Nutrition", icon: "leaf.fill",
                      title: "Eat More Fibre",
                      body: "Dietary fibre (25–38g/day) feeds beneficial gut bacteria, lowers cholesterol, and stabilises blood sugar. Excellent sources include oats, lentils, apples, broccoli, and whole grains.",
                      scienceFact: "High fibre diet lowers stroke risk by 7%"),
            
            HealthTip(category: "Nutrition", icon: "sun.and.horizon.fill",
                      title: "Don't Skip Breakfast",
                      body: "Eating breakfast within 2 hours of waking jumpstarts metabolism, improves concentration, and reduces overeating later in the day. Opt for protein and complex carbohydrates over sugary cereals.",
                      scienceFact: "Breakfast eaters have 35% lower obesity rates"),
            
            // Mental
            HealthTip(category: "Mental", icon: "brain.head.profile",
                      title: "5 Minutes of Daily Mindfulness",
                      body: "Just 5 minutes of focused breathing or mindfulness meditation per day reduces cortisol levels, lowers blood pressure, and improves focus. Apps and guided sessions make starting easy.",
                      scienceFact: "8 weeks mindfulness reduces anxiety by 40%"),
            
            HealthTip(category: "Mental", icon: "person.2.fill",
                      title: "Social Connection is Vital",
                      body: "Strong social relationships improve mental health and extend lifespan. Loneliness increases mortality risk by 26%. Make time for face-to-face contact with friends or family each week.",
                      scienceFact: "Loneliness as harmful as smoking 15 cigs/day"),
            
            HealthTip(category: "Mental", icon: "figure.outdoor.cycle",
                      title: "Exercise Boosts Mental Health",
                      body: "Physical activity releases endorphins, serotonin, and BDNF — a brain-protective protein. Even a 20-minute walk significantly reduces symptoms of depression and anxiety.",
                      scienceFact: "Exercise as effective as antidepressants for mild depression"),
        ]
    }
}
