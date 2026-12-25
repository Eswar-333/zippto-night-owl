import os
import pandas as pd
import streamlit as st

st.set_page_config(page_title="Zippto Night Owl — Analytics", layout="wide")
st.title("Zippto Night Owl: Unit Economics & Experiment Dashboard")

base_dir = os.path.dirname(__file__)
kpi = pd.read_parquet(os.path.join(base_dir, "data", "kpi_cube.parquet"))
store_costs = pd.read_parquet(os.path.join(base_dir, "data", "night_store_costs.parquet"))

# Sidebar filters
cities = sorted(kpi["city"].dropna().unique())
bands = sorted(kpi["hour_band"].dropna().unique())
weeks = sorted(kpi["week_num"].dropna().unique())
groups = sorted(kpi["experiment_group"].dropna().unique())

sel_cities = st.sidebar.multiselect("City", cities, default=cities)
sel_bands = st.sidebar.multiselect("Hour Band", bands, default=bands)
sel_weeks = st.sidebar.slider("Week Since Launch", int(min(weeks)), int(max(weeks)), (int(min(weeks)), int(max(weeks))))
sel_groups = st.sidebar.multiselect("Experiment Group", groups, default=groups)

f = kpi[
    kpi["city"].isin(sel_cities)
    & kpi["hour_band"].isin(sel_bands)
    & kpi["week_num"].between(sel_weeks[0], sel_weeks[1])
    & kpi["experiment_group"].isin(sel_groups)
].copy()

sc = store_costs[
    store_costs["city"].isin(sel_cities)
    & store_costs["week_num"].between(sel_weeks[0], sel_weeks[1])
]
night_fixed_cost = sc["night_store_cost"].sum() if "Night (00-03 IST)" in sel_bands else 0.0

delivered = f["delivered_orders"].sum()
gmv = f["delivered_gmv"].sum()
refund_gmv = f["refund_gmv"].sum()
net_rev = f["net_revenue"].sum()
var_cost = f["var_cost"].sum()
on_time_orders = f["on_time_orders"].sum()

contrib_margin = net_rev - var_cost - night_fixed_cost
margin_per_order = (contrib_margin / delivered) if delivered else 0.0
aov = (gmv / delivered) if delivered else 0.0
on_time_pct = (on_time_orders / delivered * 100.0) if delivered else 0.0
refund_rate_pct = (refund_gmv / (gmv + refund_gmv) * 100.0) if (gmv + refund_gmv) else 0.0

c1, c2, c3, c4, c5 = st.columns(5)
c1.metric("Delivered Orders", f"{delivered:,}")
c2.metric("Delivered GMV", f"₹{gmv:,.0f}")
c3.metric("AOV", f"₹{aov:,.2f}")
c4.metric("Contribution Margin / Order", f"₹{margin_per_order:,.2f}")
c5.metric("On-Time % / Refund %", f"{on_time_pct:.1f}% / {refund_rate_pct:.2f}%")

st.caption("Night contribution margin deducts ₹2,300/night for every night-enabled store (including zero-order store-nights) in the selected cities and weeks.")

# Charts & drill-down
col_l, col_r = st.columns(2)
with col_l:
    st.subheader("Weekly Delivered GMV by Hour Band")
    wk_chart = f.groupby(["week_num", "hour_band"])["delivered_gmv"].sum().unstack(fill_value=0)
    st.line_chart(wk_chart)

with col_r:
    st.subheader("Delivered Orders by Experiment Group")
    grp_chart = f.groupby("experiment_group")["delivered_orders"].sum()
    st.bar_chart(grp_chart)

st.subheader("City & Hour-Band Drill-Down")
drill = (
    f.groupby(["city", "hour_band"], as_index=False)[
        ["delivered_orders", "delivered_gmv", "refund_gmv", "net_revenue", "var_cost", "on_time_orders"]
    ]
    .sum()
)
drill["aov"] = (drill["delivered_gmv"] / drill["delivered_orders"]).round(2)
drill["on_time_pct"] = (drill["on_time_orders"] / drill["delivered_orders"] * 100).round(2)
st.dataframe(drill, use_container_width=True)
