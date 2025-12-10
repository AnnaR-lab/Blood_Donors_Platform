--Mounthly donation trends and new donors
WITH first_donation_year AS (
	SELECT user_id,
		 DATE_TRUNC('month', MIN(donation_date))::date AS first_don_year
	FROM donorsearch.donation_anon
	WHERE (donation_status = 'Принята')
	GROUP BY user_id
),
monthly_new_donors AS (
	SELECT first_don_year,
		COUNT(user_id) AS new_donors_count
	FROM first_donation_year
	GROUP BY first_don_year
),
registered_users AS (
	SELECT DATE_TRUNC('month', registration_date)::date AS registration_date,
			COUNT(id) AS new_users
	FROM donorsearch.user_anon_data
	GROUP BY DATE_TRUNC('month', registration_date)::date
),
monthly_new_donors_conversion AS (
	SELECT mnd.first_don_year,
		mnd.new_donors_count,
		ru.new_users,
		CASE 
			WHEN ru.new_users IS NULL THEN 0
			ELSE ROUND(mnd.new_donors_count/ru.new_users::NUMERIC, 2)
		END AS user_to_donor_conversion
	FROM monthly_new_donors AS mnd
	LEFT JOIN registered_users AS ru ON ru.registration_date = mnd.first_don_year
),
mounthly_donations_count AS (
	SELECT DATE_TRUNC('month', donation_date)::date as i_date, 
		COUNT(DISTINCT id) as donation_count
	FROM donorsearch.donation_anon 
	WHERE (donation_status = 'Принята')
		AND EXTRACT(YEAR FROM donation_date) IN (SELECT DISTINCT(EXTRACT(YEAR FROM registration_date)) FROM donorsearch.user_anon_data)
	GROUP BY date_trunc('month', donation_date)
	ORDER BY i_date DESC
)
SELECT mdc.i_date,
	mdc.donation_count,
	mnd.new_donors_count,
	mnd.user_to_donor_conversion,
	mnd.new_users
FROM mounthly_donations_count AS mdc
LEFT JOIN monthly_new_donors_conversion AS mnd ON mnd.first_don_year = mdc.i_date;



--Blood group distribution
WITH blood_group_info AS (
    SELECT DISTINCT id, blood_type
    FROM donorsearch.user_anon_data
    WHERE confirmed_donations > 0 AND blood_type IS NOT NULL
  		AND blood_type != 'Не знаю' 
),
donor_activity AS (
    SELECT DISTINCT 
        user_id,
        DATE_TRUNC('year', donation_date)::date AS i_year
    FROM donorsearch.donation_anon
    WHERE donation_date >= '2018-01-01'
      AND donation_date < '2025-01-01'
      AND donation_status = 'Принята'
),
blood_activity AS (
    SELECT 
        da.user_id,
        da.i_year,
        bgi.blood_type
    FROM donor_activity AS da
    INNER JOIN blood_group_info AS bgi 
        ON da.user_id = bgi.id
)
SELECT 
    i_year,
    blood_type,
    COUNT(DISTINCT user_id) AS num_donors
FROM blood_activity
WHERE blood_type IS NOT NULL
  	AND blood_type != 'Не знаю'
GROUP BY i_year, blood_type
ORDER BY i_year, blood_type;


-- Donations Geography
WITH donations_per_city AS (
	SELECT id, 
		user_id,
		CASE 
    		WHEN city = 'Москва' THEN 'Москва'
    		WHEN city = 'Санкт-Петербург' THEN 'Санкт-Петербург'
    		ELSE region
    	END AS region,
    	city
    FROM donorsearch.donation_anon
    WHERE donation_date >= '2019-01-01' AND donation_status = 'Принята'
),
users_per_city AS (
	SELECT regexp_replace(region, '.*,\s*', '') AS city,
		COUNT(id) AS total_users
	FROM donorsearch.user_anon_data
	WHERE region IS NOT NULL
	GROUP BY regexp_replace(region, '.*,\s*', '')
),
city_stat AS (
	SELECT city,
		COUNT(DISTINCT user_id) AS total_donors,
		COUNT(id) AS total_donations
	FROM donations_per_city
	GROUP BY city
),
blood_station_per_city AS (
	SELECT city,
		COUNT(DISTINCT blood_center_id) AS number_of_blood_stations
	FROM donorsearch.bs_data
	GROUP BY city
)
SELECT cs.city,
	uc.total_users,
	cs.total_donors,
	ROUND(cs.total_donors / uc.total_users::NUMERIC, 2) AS retention,
	cs.total_donations,
	ROUND(cs.total_donations / cs.total_donors::NUMERIC, 2) AS avg_donations,
	bc.number_of_blood_stations
FROM city_stat AS cs
LEFT JOIN users_per_city AS uc ON uc.city = cs.city
LEFT JOIN blood_station_per_city  AS bc ON bc.city = cs.city
WHERE cs.city <> 'Лермонтов' AND cs.total_donors IS NOT NULL AND cs.city <> 'Не указан'
ORDER BY total_donors DESC;



-- Blood Centers Information
SELECT city,
	COUNT(DISTINCT blood_center_id) AS number_of_blood_stations,
	SUM(donation_count) AS total_donations,
	SUM(donor_count) AS total_donors,
	ROUND(SUM(donation_count)/SUM(donor_count)::NUMERIC, 2) AS avg_donations
FROM donorsearch.bs_data
GROUP BY city
HAVING SUM(donor_count) > 0
ORDER BY total_donors DESC;



-- Data Preparation for Cohort Analysis
SELECT da.id AS id_donation,
	da.user_id,
	da.donation_date,
	uad.registration_date,
	EXTRACT(YEAR FROM uad.registration_date) AS reg_year,
	EXTRACT(YEAR FROM da.donation_date) AS don_year,
	CASE
		WHEN uad.donations_before_registration > 0 THEN 'Donor'
		WHEN uad.donations_before_registration IS NULL THEN 'New Donor'
		ELSE 'New Donor'
	END AS donor_type
FROM donorsearch.donation_anon da
LEFT JOIN donorsearch.user_anon_data uad ON uad.id = da.user_id
WHERE donation_status = 'Принята' 
	AND (donation_date BETWEEN '2018-01-01' AND '2024-01-01')
	AND country = 'Россия'
	AND uad.registration_date < da.donation_date;

-- Donors Behavior Models
WITH donation_data AS(
	SELECT da.id AS id_donation,
		da.user_id AS id_donor,
		da.donation_date
	FROM donorsearch.donation_anon da
	WHERE donation_status = 'Принята'
		AND country = 'Россия'
		AND donation_date >= '1975-01-01' 
		AND donation_date <'2024-01-01'
),
user_data AS (
	SELECT uad.id AS id_donor,
		uad.registration_date,
		CASE
			WHEN uad.donations_before_registration > 0 THEN 'Donor'
			WHEN uad.donations_before_registration IS NULL THEN 'New Donor'
			ELSE 'New Donor'
		END AS donor_type,
		uad.gender,
		uad.birth_date,
		uad.confirmed_donations
	FROM donorsearch.user_anon_data uad
),
data_activity AS (
	SELECT id_donor,
				MIN(donation_date) AS don_start_date,
				MAX(donation_date) AS don_last_date,
				EXTRACT(YEAR FROM AGE(MAX(donation_date), MIN(donation_date))) AS total_years,
				COUNT(id_donation) AS total_donations
		FROM donation_data dd
		GROUP BY id_donor
)
SELECT 
    ud.id_donor,
    CASE
        WHEN ud.confirmed_donations = 0 THEN 'Potential'
        WHEN ud.confirmed_donations = 1 THEN 'New'
        WHEN da.don_last_date < '2023-06-01' THEN 'Lost'
        WHEN da.total_donations / COALESCE(NULLIF(da.total_years, 0), 1) > 2 THEN 'Active'
        WHEN da.total_donations / COALESCE(NULLIF(da.total_years, 0), 1) <= 2 THEN 'Stable'
        ELSE NULL
    END AS behavior_group,
    ud.gender,
    ud.donor_type,
    EXTRACT('year' FROM AGE(da.don_start_date, ud.birth_date)) AS age_first_donation
FROM user_data ud
LEFT JOIN data_activity da USING(id_donor);



-- Donors Geography
WITH donors_per_region_corrected AS (
	SELECT id, 
		user_id,
		CASE 
    		WHEN city = 'Москва' THEN 'Москва'
    		WHEN city = 'Санкт-Петербург' THEN 'Санкт-Петербург'
    		ELSE region
    	END AS region,
    	city,
    	DATE_TRUNC('year', donation_date)::date AS donation_year
    FROM donorsearch.donation_anon
    WHERE donation_date >= '2019-01-01' AND donation_date < '2024-01-01' AND donation_status = 'Принята'
)
SELECT region,
	donation_year AS d_year,
	COUNT(DISTINCT user_id) AS total_donors,
	COUNT(id) AS total_donations,
	COUNT(DISTINCT region) AS num_region,
	COUNT(DISTINCT city) AS num_city
FROM donors_per_region_corrected
GROUP BY region, donation_year
ORDER BY total_donors DESC;


--EVENTS ACTIVITY
WITH donor_event AS (
	SELECT event_id,
			COUNT(donor_id) AS donor_number
	FROM donorsearch.user_donation
	GROUP BY event_id
),
event_stat AS (
	SELECT e.id AS event_id,
		DATE_TRUNC('month', e.event_begin)::date as event_month,
		e.reg_count,
		de.donor_number 
	FROM donorsearch.events e
	LEFT JOIN donor_event de ON de.event_id = e.id
),
all_donations AS (
	SELECT DATE_TRUNC('month', donation_date)::date AS month_donation,
			COUNT(id) AS total_donations
	FROM donorsearch.donation_anon 
	GROUP BY  DATE_TRUNC('month', donation_date)
)
SELECT e.event_month,
		ad.total_donations,
		COUNT(DISTINCT e.event_id) as total_events,
		SUM(e.reg_count ) AS reg_donors_number,
		SUM(e.donor_number) AS total_donors
FROM event_stat e
LEFT JOIN all_donations ad ON e.event_month = ad.month_donation
GROUP BY e.event_month, ad.total_donations;



-- Evaluation of the impact of the bonus system on donation frequency
WITH bonus_activity AS (
	SELECT DISTINCT u.id,
          u.confirmed_donations,
          COALESCE(b.user_bonus_count, 0) AS user_bonus_count,
          u.count_bonuses_taken AS used_bonuses
  	FROM donorsearch.user_anon_data u
   	LEFT JOIN donorsearch.user_anon_bonus b ON u.id = b.user_id
   	WHERE u.confirmed_donations > 0
)
SELECT CASE
           WHEN user_bonus_count > 0 THEN 'Received bonuses'
           ELSE 'No bonuses'
       END AS bonus_status,
       COUNT(id) AS donors_count,
       ROUND(AVG(confirmed_donations), 2) AS average_donations,
       ROUND(AVG(used_bonuses), 2) AS avg_used_bonuses,
       ROUND(AVG(user_bonus_count), 2) AS avg_tot_bonuses
FROM bonus_activity
GROUP BY bonus_status;

--bonus_status    |donors_count|average_donations|avg_used_bonuses|avg_tot_bonuses|
------------------+------------+-----------------+----------------+---------------+
--Received bonuses|        9329|             9.46|            2.26|           2.26|
--No bonuses      |       29308|             4.59|            0.00|           0.00|


-- Bonus Partners
SELECT partner, bonus_name,
	COUNT(id)
FROM donorsearch.user_anon_bonus
GROUP BY partner, bonus_name 
ORDER BY COUNT(id) DESC;



--Study the engagement of new donors through social media with DATE
WITH users_data AS (
	SELECT id AS user_id,
		DATE_TRUNC('month', registration_date)::date AS month_registration,
		CASE
           WHEN autho_vk THEN 'ВКонтакте'
           WHEN autho_ok THEN 'Одноклассники'
           WHEN autho_tg THEN 'Telegram'
           WHEN autho_yandex THEN 'Яндекс'
           WHEN autho_google THEN 'Google'
           ELSE 'Без авторизации через соцсети'
       	END AS social_media,
       	CASE 
       		WHEN confirmed_donations > 0 AND donations_before_registration = 0 THEN 'First-Time Donor'
       		WHEN confirmed_donations > 0 AND donations_before_registration IS NULL THEN 'First-Time Donor'
       		WHEN confirmed_donations > 0 AND donations_before_registration > 0 THEN 'Repeated Donor'
       		WHEN confirmed_donations = 0 THEN 'Potential'
       		ELSE 'Potential'
       	END AS donor_type,
       	confirmed_donations
     FROM donorsearch.user_anon_data
)
SELECT month_registration,
		social_media,
		donor_type,
       COUNT(DISTINCT user_id) AS donors_count,
       ROUND(AVG(confirmed_donations), 2) AS average_donations
FROM users_data
GROUP BY month_registration,
		social_media,
		donor_type;


