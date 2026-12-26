-- PYJAMA PARTY
-- Lot 9 : À distance ou en présentiel, DANS LE MILLE, définitions, réponses à l'oral et votes à main levée.
--
-- 1. Mode de participation : `rooms.play_mode` garde ses valeurs (`online` = à distance,
--    `in_person` = en présentiel). Les nouvelles salles sont « à distance » par défaut.
-- 2. Devine le mot : chaque mot reçoit une définition et un exemple, rangés dans
--    `secret_data` et lisibles seulement à la révélation (ou par le présentateur).
-- 3. En présentiel : l'hôte (ou le présentateur) note qui a trouvé à voix haute
--    (Photo Mystère, Devine la chanson, Qui connaît mieux qui ?), et enregistre le
--    vote à main levée de chaque participant pour Le plus susceptible.
-- 4. DANS LE MILLE : deux équipes, un maître du jeu par équipe, une grille de 20 images.
--    La répartition secrète (`secret_data.key`) n'est lue que par les maîtres, via
--    `get_dlm_key`, puis par tous une fois la manche terminée.
--    Déroulé dans `round_data.phase` : clue → guess → clue … → revealed.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Mode de participation
-- ---------------------------------------------------------------------------
ALTER TABLE public.rooms ALTER COLUMN play_mode SET DEFAULT 'online';

CREATE OR REPLACE FUNCTION public.create_room (
  p_name        text,
  p_visibility  text,
  p_max_players integer,
  p_game_ids    text[],
  p_nickname    text,
  p_avatar_key  text    DEFAULT 'moon'::text,
  p_play_mode   text    DEFAULT 'online'::text,
  p_is_adult    boolean DEFAULT false,
  p_language    text    DEFAULT 'fr'::text
)
  RETURNS TABLE (
    room_id   uuid,
    join_code text
  )
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
declare
  v_user_id uuid := auth.uid();
  v_room_id uuid;
  v_code text;
  v_alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_game_ids text[];
begin
  if v_user_id is null then
    raise exception 'Une session joueur est nécessaire.';
  end if;

  if char_length(trim(p_name)) not between 2 and 48 then
    raise exception 'Le nom de la salle doit contenir entre 2 et 48 caractères.';
  end if;

  if char_length(trim(p_nickname)) not between 2 and 24 then
    raise exception 'Le pseudo doit contenir entre 2 et 24 caractères.';
  end if;

  if p_visibility not in ('private', 'public') then
    raise exception 'Type de salle invalide.';
  end if;

  if coalesce(p_play_mode, '') not in ('in_person', 'online') then
    raise exception 'Mode de jeu invalide.';
  end if;

  if coalesce(p_language, '') not in ('fr', 'en') then
    raise exception 'Langue invalide.';
  end if;

  if p_max_players is null or p_max_players not between 2 and 30 then
    raise exception 'Une salle accueille de 2 à 30 joueurs.';
  end if;

  if p_game_ids is null or cardinality(p_game_ids) = 0 then
    raise exception 'Sélectionne au moins un jeu.';
  end if;

  if exists (
    select 1 from unnest(p_game_ids) as selected(game_id)
    where not exists (
      select 1 from public.game_catalog c where c.id = selected.game_id and c.is_available
    )
  ) then
    raise exception 'Un ou plusieurs jeux sélectionnés sont inconnus.';
  end if;

  -- Sans doublon, dans l'ordre choisi par l'hôte.
  select array_agg(game_id order by first_position)
  into v_game_ids
  from (
    select game_id, min(position) as first_position
    from unnest(p_game_ids) with ordinality as selected(game_id, position)
    group by game_id
  ) as ordered;

  loop
    v_code := '';
    for i in 1..6 loop
      v_code := v_code ||
        substr(v_alphabet, floor(random() * length(v_alphabet))::integer + 1, 1);
    end loop;

    exit when not exists (
      select 1
      from public.room_secrets rs
      where rs.join_code = v_code
    );
  end loop;

  insert into public.rooms (
    host_id, name, visibility, max_players, game_ids, play_mode, is_adult, language
  )
  values (
    v_user_id, trim(p_name), p_visibility, p_max_players, v_game_ids,
    p_play_mode, coalesce(p_is_adult, false), p_language
  )
  returning id into v_room_id;

  insert into public.room_secrets as rs (room_id, join_code)
  values (v_room_id, v_code);

  insert into public.room_members (
    room_id, user_id, nickname, avatar_key
  )
  values (
    v_room_id, v_user_id, trim(p_nickname),
    coalesce(nullif(trim(p_avatar_key), ''), 'moon')
  );

  return query select v_room_id, v_code;
end;
$function$;

-- ---------------------------------------------------------------------------
-- 2. Définitions de Devine le mot
-- ---------------------------------------------------------------------------
UPDATE public.game_content gc
SET payload = gc.payload || jsonb_build_object('definition', d.definition, 'example', d.example), updated_at = now()
FROM (VALUES
  ('fr', 'Lubrifiant', 'Produit qui rend une surface glissante pour réduire les frottements.', 'Un peu d’huile sert de lubrifiant à la charnière qui grince.'),
  ('fr', 'Menottes', 'Paire d’anneaux reliés qui attachent les poignets.', 'Le policier sort les menottes à la fin du film.'),
  ('fr', 'Vibromasseur', 'Appareil qui vibre, utilisé pour le massage ou le plaisir intime.', 'Elle a reçu un vibromasseur en cadeau, en rigolant.'),
  ('fr', 'Amant', 'Personne avec qui l’on a une relation amoureuse, souvent secrète.', 'Dans la pièce, l’amant se cache dans le placard.'),
  ('fr', 'Baiser volé', 'Bisou donné par surprise, sans l’avoir prévu.', 'Un baiser volé sous le gui, et tout le monde applaudit.'),
  ('fr', 'Célibataire', 'Personne qui n’est pas en couple.', 'Il est célibataire depuis l’été.'),
  ('fr', 'Coup de foudre', 'Amour immédiat, ressenti dès la première rencontre.', 'Ils se sont vus au marché : coup de foudre.'),
  ('fr', 'Ex', 'Ancien ou ancienne partenaire amoureux.', 'Elle a croisé son ex au supermarché.'),
  ('fr', 'Infidélité', 'Fait de tromper son ou sa partenaire.', 'La série tourne autour d’une infidélité.'),
  ('fr', 'Jalousie', 'Peur ou colère de voir quelqu’un s’intéresser à une autre personne que soi.', 'Sa jalousie a gâché la soirée.'),
  ('fr', 'Lune de miel', 'Voyage ou période heureuse juste après le mariage.', 'Ils partent en lune de miel à Zanzibar.'),
  ('fr', 'Maîtresse', 'Femme qui a une relation secrète avec une personne en couple ; aussi, enseignante d’école.', 'La maîtresse a distribué les cahiers.'),
  ('fr', 'Rupture', 'Fin d’une relation amoureuse.', 'Après la rupture, il a mangé trois pots de glace.'),
  ('fr', 'Crocodile', 'Grand reptile aux mâchoires puissantes qui vit près des fleuves.', 'Le crocodile attendait immobile au bord du fleuve.'),
  ('fr', 'Girafe', 'Animal d’Afrique au très long cou, tacheté.', 'La girafe mange les feuilles en haut des arbres.'),
  ('fr', 'Hérisson', 'Petit mammifère couvert de piquants qui se roule en boule.', 'Un hérisson traverse le jardin la nuit.'),
  ('fr', 'Moustique', 'Petit insecte volant dont la piqûre démange.', 'Un moustique m’a réveillé toute la nuit.'),
  ('fr', 'Papillon', 'Insecte aux grandes ailes colorées, né d’une chenille.', 'Un papillon s’est posé sur la fleur.'),
  ('fr', 'Perroquet', 'Oiseau coloré capable d’imiter la voix humaine.', 'Le perroquet répète « bonjour » à chaque visiteur.'),
  ('fr', 'Pingouin', 'Oiseau marin noir et blanc des régions froides.', 'Le pingouin plonge pour attraper un poisson.'),
  ('fr', 'Crush', 'Personne pour qui l’on a une attirance, souvent secrète.', 'Il rougit dès que son crush entre dans la pièce.'),
  ('fr', 'Fessée', 'Petite tape donnée sur les fesses.', 'Dans le film, la fessée était un jeu entre adultes consentants.'),
  ('fr', 'Nuit blanche', 'Nuit passée sans dormir.', 'On a fait une nuit blanche à jouer aux cartes.'),
  ('fr', 'Préliminaires', 'Caresses et gestes tendres avant un rapport intime.', 'Le magazine parlait de l’importance des préliminaires.'),
  ('fr', 'Quickie', 'Moment intime très rapide, sur le vif.', 'Ils ont ri en parlant d’un quickie avant le dîner.'),
  ('fr', 'Aphrodisiaque', 'Aliment ou produit réputé stimuler le désir.', 'On dit que le chocolat est aphrodisiaque.'),
  ('fr', 'Lingerie', 'Sous-vêtements, souvent fins et élégants.', 'La boutique de lingerie a ouvert en face.'),
  ('fr', 'Séduction', 'Art de plaire et d’attirer quelqu’un.', 'Il a sorti son meilleur jeu de séduction.'),
  ('fr', 'Clitoris', 'Organe féminin très sensible, dédié au plaisir.', 'Le cours d’éducation sexuelle a expliqué le rôle du clitoris.'),
  ('fr', 'Éjaculation', 'Expulsion de sperme au moment de l’orgasme masculin.', 'Le médecin a répondu aux questions sur l’éjaculation.'),
  ('fr', 'Érection', 'Fait de se dresser ; se dit notamment du pénis.', 'L’érection d’un monument prend des années.'),
  ('fr', 'Langue', 'Organe dans la bouche qui sert à goûter et à parler ; aussi, un idiome.', 'Elle parle trois langues.'),
  ('fr', 'Point G', 'Zone intime réputée très sensible.', 'L’article se demandait si le point G existe vraiment.'),
  ('fr', 'Suçon', 'Marque rouge laissée sur la peau par un baiser appuyé.', 'Il cachait son suçon sous une écharpe.'),
  ('fr', 'Tatouage', 'Dessin permanent fait à l’encre sous la peau.', 'Elle a un petit tatouage d’étoile au poignet.'),
  ('fr', 'Téton', 'Pointe du sein.', 'Le bébé tète au téton de sa mère.'),
  ('fr', 'Fantasme', 'Scénario imaginé qui fait rêver ou envie.', 'Son fantasme : un voyage en montgolfière.'),
  ('fr', 'Libido', 'Désir sexuel, envie intime.', 'Le stress fait baisser la libido.'),
  ('fr', 'Voyeur', 'Personne qui aime regarder les autres en secret.', 'Le voisin voyeur s’est fait surprendre aux jumelles.'),
  ('fr', 'Bain moussant', 'Bain chaud rempli de mousse parfumée.', 'Rien de tel qu’un bain moussant après la randonnée.'),
  ('fr', 'Massage', 'Pression et frottements des muscles pour détendre.', 'Un massage des épaules après le travail.'),
  ('fr', 'Anniversaire', 'Jour qui fête la date de naissance ou un événement.', 'On a soufflé les bougies de son anniversaire.'),
  ('fr', 'Mariage', 'Union officielle de deux personnes, et la fête qui l’accompagne.', 'Le mariage a lieu samedi à la mairie.'),
  ('fr', 'Saint-Valentin', 'Fête des amoureux, le 14 février.', 'Pour la Saint-Valentin, il a offert des roses.'),
  ('fr', 'Fantôme', 'Esprit d’un mort qui apparaîtrait aux vivants.', 'On raconte qu’un fantôme hante le grenier.'),
  ('fr', 'Orgasme', 'Sommet du plaisir sexuel.', 'Le podcast parlait d’orgasme sans tabou.'),
  ('fr', 'Préservatif', 'Protection en latex contre les grossesses et les infections.', 'L’infirmière distribue des préservatifs gratuitement.'),
  ('fr', 'Aéroport', 'Lieu où décollent et atterrissent les avions.', 'On doit être à l’aéroport deux heures avant.'),
  ('fr', 'Bibliothèque', 'Lieu ou meuble où l’on range et prête des livres.', 'Elle révise à la bibliothèque municipale.'),
  ('fr', 'Plage', 'Bord de mer couvert de sable ou de galets.', 'On a passé l’après-midi à la plage.'),
  ('fr', 'Volcan', 'Montagne qui peut cracher de la lave.', 'Le volcan s’est réveillé après cent ans.'),
  ('fr', 'Kamasutra', 'Ancien traité indien sur l’amour et ses positions.', 'Ils ont trouvé un vieux Kamasutra au grenier.'),
  ('fr', 'Camping', 'Vacances sous la tente ou en caravane.', 'Cet été, on part en camping au bord du lac.'),
  ('fr', 'Football', 'Sport où deux équipes tentent de marquer avec un ballon au pied.', 'Le match de football passe ce soir.'),
  ('fr', 'Karaoké', 'Jeu où l’on chante sur la musique en lisant les paroles.', 'Il a chanté du Céline Dion au karaoké.'),
  ('fr', 'Toboggan', 'Pente lisse sur laquelle on glisse.', 'Les enfants font la queue pour le toboggan.'),
  ('fr', 'Trampoline', 'Toile tendue sur laquelle on rebondit.', 'Ils sautent sur le trampoline du jardin.'),
  ('fr', 'Astronaute', 'Personne qui voyage dans l’espace.', 'L’astronaute flotte dans la station spatiale.'),
  ('fr', 'Boulanger', 'Artisan qui fait le pain.', 'Le boulanger ouvre à six heures.'),
  ('fr', 'Dentiste', 'Médecin qui soigne les dents.', 'J’ai rendez-vous chez le dentiste mardi.'),
  ('fr', 'Magicien', 'Artiste qui fait des tours de magie.', 'Le magicien a sorti un lapin du chapeau.'),
  ('fr', 'Pompier', 'Personne qui éteint les incendies et porte secours.', 'Les pompiers sont arrivés en cinq minutes.'),
  ('fr', 'Arc-en-ciel', 'Arc de couleurs dans le ciel après la pluie.', 'Un arc-en-ciel est apparu au-dessus du lac.'),
  ('fr', 'Désert', 'Région très sèche, souvent de sable.', 'Ils ont traversé le désert à dos de chameau.'),
  ('fr', 'Orage', 'Mauvais temps avec éclairs et tonnerre.', 'L’orage a coupé l’électricité.'),
  ('fr', 'Chocolat', 'Douceur faite à partir de cacao.', 'Une tablette de chocolat noir, s’il te plaît.'),
  ('fr', 'Crêpe', 'Galette fine cuite à la poêle.', 'On fait sauter les crêpes à la Chandeleur.'),
  ('fr', 'Fromage', 'Aliment fait à partir de lait caillé.', 'Un plateau de fromage pour finir le repas.'),
  ('fr', 'Pastèque', 'Gros fruit vert à la chair rouge et juteuse.', 'Une tranche de pastèque bien fraîche.'),
  ('fr', 'Piment', 'Petit légume qui pique la bouche.', 'Attention, ce piment est très fort.'),
  ('fr', 'Pizza', 'Pâte garnie de sauce tomate et de fromage, cuite au four.', 'On commande une pizza ce soir ?'),
  ('fr', 'Casserole', 'Récipient de cuisine à manche pour cuire.', 'Le lait déborde de la casserole.'),
  ('fr', 'Échelle', 'Objet à barreaux pour monter en hauteur.', 'Il grimpe à l’échelle pour cueillir les mangues.'),
  ('fr', 'Guirlande', 'Décoration en ruban ou lumineuse qu’on suspend.', 'On a accroché la guirlande au sapin.'),
  ('fr', 'Miroir', 'Surface qui reflète les images.', 'Elle se recoiffe devant le miroir.'),
  ('fr', 'Oreiller', 'Coussin sur lequel on pose la tête pour dormir.', 'Bataille d’oreillers dans la chambre !'),
  ('fr', 'Parapluie', 'Objet qu’on ouvre pour se protéger de la pluie.', 'J’ai encore oublié mon parapluie.'),
  ('fr', 'Poubelle', 'Récipient pour jeter les déchets.', 'C’est ton tour de sortir la poubelle.'),
  ('fr', 'Réveil', 'Appareil qui sonne pour nous réveiller.', 'Mon réveil sonne à six heures.'),
  ('fr', 'Téléphone', 'Appareil pour appeler et envoyer des messages.', 'Il ne lâche jamais son téléphone.'),
  ('fr', 'Valise', 'Bagage rigide pour transporter ses affaires en voyage.', 'Ma valise est trop lourde.'),
  ('fr', 'Nudiste', 'Personne qui vit ou se baigne sans vêtements, dans des lieux prévus.', 'La plage du bout est réservée aux nudistes.'),
  ('fr', 'Andromaque', 'Position intime où une personne est assise sur l’autre ; aussi, héroïne de Racine.', 'Andromaque est une tragédie de Racine.'),
  ('fr', 'Levrette', 'Position intime où l’un se tient à quatre pattes.', 'Le quiz de magazine citait la levrette.'),
  ('fr', 'Missionnaire', 'Position intime classique, face à face ; aussi, personne envoyée en mission religieuse.', 'Le missionnaire est parti enseigner au village.'),
  ('fr', 'Soixante-neuf', 'Le nombre 69 ; aussi, position intime tête-bêche.', 'Soixante-neuf, c’est le numéro de notre table.'),
  ('fr', 'Bondage', 'Pratique qui consiste à attacher son ou sa partenaire, avec accord.', 'Le film évoquait le bondage avec humour.'),
  ('fr', 'Cunnilingus', 'Caresse intime buccale pratiquée sur une femme.', 'Le livre d’éducation sexuelle définissait le cunnilingus.'),
  ('fr', 'Échangisme', 'Pratique où des couples échangent leurs partenaires.', 'Le reportage parlait d’échangisme.'),
  ('fr', 'Fellation', 'Caresse intime buccale pratiquée sur un homme.', 'Le documentaire abordait la fellation sans détour.'),
  ('fr', 'Masturbation', 'Fait de se donner du plaisir à soi-même.', 'Le médecin a dit que la masturbation est normale.'),
  ('fr', 'Orgie', 'Fête où l’on se livre à tous les excès.', 'Une orgie de gâteaux au goûter !'),
  ('fr', 'Plan à trois', 'Moment intime à trois personnes.', 'La série évoque un plan à trois.'),
  ('fr', 'Sodomie', 'Rapport sexuel anal.', 'Le cours abordait la sodomie et le consentement.'),
  ('fr', 'Dominatrice', 'Personne qui aime commander et prendre le contrôle, notamment dans l’intimité.', 'Elle joue une dominatrice dans la pièce.'),
  ('fr', 'Friendzone', 'Situation où l’on reste « juste ami » avec quelqu’un qui nous plaît.', 'Il est coincé dans la friendzone depuis deux ans.'),
  ('fr', 'Ghosting', 'Fait de disparaître sans prévenir et de ne plus répondre.', 'Après trois rendez-vous, il a fait du ghosting.'),
  ('fr', 'Râteau', 'Refus net à une avance amoureuse ; aussi, outil de jardin.', 'Il s’est pris un râteau devant tout le monde.'),
  ('fr', 'Rencard', 'Rendez-vous, souvent amoureux.', 'Elle a un rencard ce soir.'),
  ('fr', 'Sexto', 'Message ou photo à caractère sexuel envoyé par téléphone.', 'Ne jamais envoyer un sexto sans l’accord de l’autre.'),
  ('fr', 'Film érotique', 'Film qui met en scène le désir et la sensualité.', 'Le film érotique passait tard sur la télé.'),
  ('fr', 'Pole dance', 'Danse acrobatique autour d’une barre verticale.', 'Elle prend des cours de pole dance pour la forme.'),
  ('fr', 'Strip-tease', 'Spectacle où l’on se déshabille lentement.', 'Pour rire, il a fait un faux strip-tease en pull.'),
  ('fr', 'Sous-marin', 'Bateau qui navigue sous l’eau.', 'Le sous-marin remonte à la surface.'),
  ('fr', 'Bas résille', 'Bas en maille ajourée, comme un filet.', 'Elle porte des bas résille pour le spectacle.'),
  ('fr', 'Chaussette', 'Vêtement qui couvre le pied.', 'J’ai encore perdu une chaussette.'),
  ('fr', 'Corset', 'Vêtement serré qui affine la taille.', 'La robe d’époque se porte avec un corset.'),
  ('fr', 'Décolleté', 'Ouverture d’un vêtement qui dégage le cou et la poitrine.', 'Une robe au décolleté dans le dos.'),
  ('fr', 'Écharpe', 'Longue bande de tissu qu’on enroule autour du cou.', 'Prends ton écharpe, il fait froid.'),
  ('fr', 'Nuisette', 'Chemise de nuit courte et légère.', 'Elle dort en nuisette l’été.'),
  ('fr', 'Porte-jarretelles', 'Ceinture qui retient les bas.', 'Le porte-jarretelles fait partie du costume de cabaret.'),
  ('fr', 'Pyjama', 'Vêtement qu’on porte pour dormir.', 'Ce soir, soirée pyjama !'),
  ('fr', 'String', 'Culotte très échancrée à l’arrière.', 'Un string de bain fluo sur la plage.'),
  ('en', 'Handcuffs', 'A pair of linked rings that lock around the wrists.', 'The officer pulled out the handcuffs at the end of the film.'),
  ('en', 'Lubricant', 'A product that makes a surface slippery to reduce friction.', 'A drop of oil works as lubricant for the squeaky hinge.'),
  ('en', 'Vibrator', 'A vibrating device used for massage or intimate pleasure.', 'She got a vibrator as a joke gift.'),
  ('en', 'Butterfly', 'An insect with large colourful wings, born from a caterpillar.', 'A butterfly landed on the flower.'),
  ('en', 'Crocodile', 'A large reptile with powerful jaws that lives near rivers.', 'The crocodile waited motionless by the river.'),
  ('en', 'Giraffe', 'A spotted African animal with a very long neck.', 'The giraffe eats leaves from the treetops.'),
  ('en', 'Hedgehog', 'A small spiny mammal that rolls into a ball.', 'A hedgehog crosses the garden at night.'),
  ('en', 'Mosquito', 'A small flying insect whose bite itches.', 'A mosquito kept me awake all night.'),
  ('en', 'Parrot', 'A colourful bird that can imitate human speech.', 'The parrot says hello to every visitor.'),
  ('en', 'Penguin', 'A black and white seabird from cold regions.', 'The penguin dives to catch a fish.'),
  ('en', 'Crush', 'Someone you are attracted to, often secretly.', 'He blushes whenever his crush walks in.'),
  ('en', 'Cleavage', 'The space between the breasts shown by a low neckline.', 'The dress shows a little cleavage.'),
  ('en', 'Clitoris', 'A very sensitive female organ dedicated to pleasure.', 'The sex-ed class explained the role of the clitoris.'),
  ('en', 'Ejaculation', 'The release of semen at the male climax.', 'The doctor answered questions about ejaculation.'),
  ('en', 'Erection', 'The act of standing upright; notably said of the penis.', 'The erection of the monument took years.'),
  ('en', 'G-spot', 'An intimate area said to be very sensitive.', 'The article asked whether the G-spot really exists.'),
  ('en', 'Hickey', 'A red mark left on the skin by a strong kiss.', 'He hid his hickey under a scarf.'),
  ('en', 'Nipple', 'The tip of the breast.', 'The baby feeds from the nipple.'),
  ('en', 'Tattoo', 'A permanent ink drawing under the skin.', 'She has a small star tattoo on her wrist.'),
  ('en', 'Tongue', 'The organ in the mouth used to taste and speak.', 'The soup burned my tongue.'),
  ('en', 'Kamasutra', 'An ancient Indian text about love and its positions.', 'They found an old Kamasutra in the attic.'),
  ('en', 'Aphrodisiac', 'A food or product said to boost desire.', 'Some say chocolate is an aphrodisiac.'),
  ('en', 'Lingerie', 'Underwear, often delicate and elegant.', 'A lingerie shop opened across the street.'),
  ('en', 'Seduction', 'The art of charming and attracting someone.', 'He pulled out his best seduction moves.'),
  ('en', 'Corset', 'A tight garment that slims the waist.', 'The period dress is worn with a corset.'),
  ('en', 'Fishnets', 'Stockings with an open, net-like mesh.', 'She wears fishnets for the show.'),
  ('en', 'Negligee', 'A short, light nightdress.', 'She sleeps in a negligee in summer.'),
  ('en', 'Pyjamas', 'Clothes you wear to sleep.', 'Tonight is a pyjama party!'),
  ('en', 'Scarf', 'A long piece of fabric wrapped around the neck.', 'Take your scarf, it is cold.'),
  ('en', 'Sock', 'A garment that covers the foot.', 'I lost another sock.'),
  ('en', 'Suspender belt', 'A belt that holds up stockings.', 'The suspender belt is part of the cabaret costume.'),
  ('en', 'Thong', 'Underwear with a very narrow back.', 'A neon thong swimsuit on the beach.'),
  ('en', 'Fantasy', 'An imagined scenario you dream about or long for.', 'Her fantasy: a hot-air balloon trip.'),
  ('en', 'Libido', 'Sexual desire.', 'Stress lowers the libido.'),
  ('en', 'Voyeur', 'Someone who likes watching others in secret.', 'The voyeur neighbour got caught with binoculars.'),
  ('en', 'Birthday', 'The day that celebrates the date someone was born.', 'We blew out the candles on her birthday.'),
  ('en', 'Valentine’s Day', 'Lovers’ day, on 14 February.', 'On Valentine’s Day he brought roses.'),
  ('en', 'Wedding', 'The official union of two people and the party around it.', 'The wedding is on Saturday at the town hall.'),
  ('en', 'Cheese', 'Food made from curdled milk.', 'A cheese board to end the meal.'),
  ('en', 'Chilli', 'A small vegetable that burns the mouth.', 'Careful, this chilli is very hot.'),
  ('en', 'Chocolate', 'A treat made from cocoa.', 'A bar of dark chocolate, please.'),
  ('en', 'Pancake', 'A thin flat cake cooked in a pan.', 'We flip pancakes on Sunday mornings.'),
  ('en', 'Pizza', 'Dough topped with tomato sauce and cheese, baked in an oven.', 'Shall we order a pizza tonight?'),
  ('en', 'Watermelon', 'A large green fruit with juicy red flesh.', 'A cold slice of watermelon.'),
  ('en', 'Ghost', 'The spirit of a dead person said to appear to the living.', 'They say a ghost haunts the attic.'),
  ('en', 'All-nighter', 'A night spent without sleeping.', 'We pulled an all-nighter playing cards.'),
  ('en', 'Foreplay', 'Caresses and tender gestures before intimacy.', 'The magazine talked about the importance of foreplay.'),
  ('en', 'Quickie', 'A very quick intimate moment.', 'They laughed about a quickie before dinner.'),
  ('en', 'Spanking', 'Light slaps on the bottom.', 'In the film, spanking was a game between consenting adults.'),
  ('en', 'Condom', 'A latex sheath that protects against pregnancy and infections.', 'The nurse hands out free condoms.'),
  ('en', 'Orgasm', 'The peak of sexual pleasure.', 'The podcast talked about orgasm without taboo.'),
  ('en', 'Astronaut', 'A person who travels into space.', 'The astronaut floats in the space station.'),
  ('en', 'Baker', 'A craftsperson who makes bread.', 'The baker opens at six.'),
  ('en', 'Dentist', 'A doctor who treats teeth.', 'I have a dentist appointment on Tuesday.'),
  ('en', 'Firefighter', 'A person who puts out fires and rescues people.', 'The firefighters arrived in five minutes.'),
  ('en', 'Magician', 'A performer who does magic tricks.', 'The magician pulled a rabbit out of a hat.'),
  ('en', 'Camping', 'A holiday in a tent or caravan.', 'This summer we are going camping by the lake.'),
  ('en', 'Football', 'A sport where two teams try to score with a ball.', 'The football match is on tonight.'),
  ('en', 'Karaoke', 'Singing along to music while reading the lyrics.', 'He sang a ballad at karaoke.'),
  ('en', 'Slide', 'A smooth slope you slide down.', 'The children queue for the slide.'),
  ('en', 'Trampoline', 'A stretched sheet you bounce on.', 'They jump on the garden trampoline.'),
  ('en', 'Break-up', 'The end of a romantic relationship.', 'After the break-up he ate three tubs of ice cream.'),
  ('en', 'Cheating', 'Being unfaithful to your partner, or breaking the rules.', 'The series revolves around cheating.'),
  ('en', 'Ex', 'A former romantic partner.', 'She ran into her ex at the supermarket.'),
  ('en', 'Honeymoon', 'A trip or happy time right after the wedding.', 'They are going to Zanzibar for their honeymoon.'),
  ('en', 'Jealousy', 'Fear or anger at seeing someone take interest in another person.', 'His jealousy ruined the evening.'),
  ('en', 'Love at first sight', 'Instant love, felt at the first meeting.', 'They met at the market: love at first sight.'),
  ('en', 'Lover', 'Someone you have a romantic relationship with, often secret.', 'In the play, the lover hides in the wardrobe.'),
  ('en', 'Mistress', 'A woman in a secret relationship with someone who is taken.', 'The novel is about a king and his mistress.'),
  ('en', 'Single', 'Not in a relationship.', 'He has been single since the summer.'),
  ('en', 'Stolen kiss', 'A kiss given by surprise.', 'A stolen kiss under the mistletoe, and everyone cheered.'),
  ('en', 'Desert', 'A very dry region, often sandy.', 'They crossed the desert on camels.'),
  ('en', 'Rainbow', 'An arc of colours in the sky after rain.', 'A rainbow appeared over the lake.'),
  ('en', 'Thunderstorm', 'Bad weather with lightning and thunder.', 'The thunderstorm cut the power.'),
  ('en', 'Alarm clock', 'A device that rings to wake us up.', 'My alarm clock goes off at six.'),
  ('en', 'Bin', 'A container for rubbish.', 'It is your turn to take out the bin.'),
  ('en', 'Ladder', 'An object with rungs to climb up.', 'He climbs the ladder to pick mangoes.'),
  ('en', 'Mirror', 'A surface that reflects images.', 'She fixes her hair in the mirror.'),
  ('en', 'Phone', 'A device to call and send messages.', 'He never puts his phone down.'),
  ('en', 'Pillow', 'A cushion you rest your head on to sleep.', 'Pillow fight in the bedroom!'),
  ('en', 'Saucepan', 'A cooking pot with a handle.', 'The milk boils over the saucepan.'),
  ('en', 'Suitcase', 'A rigid bag to carry your things when travelling.', 'My suitcase is too heavy.'),
  ('en', 'Tinsel', 'Shiny decorative strands you hang up.', 'We hung tinsel on the tree.'),
  ('en', 'Umbrella', 'An object you open to keep the rain off.', 'I forgot my umbrella again.'),
  ('en', 'Nudist', 'Someone who lives or swims without clothes in places meant for it.', 'The far beach is for nudists.'),
  ('en', 'Airport', 'A place where planes take off and land.', 'We must be at the airport two hours early.'),
  ('en', 'Beach', 'The seashore, covered with sand or pebbles.', 'We spent the afternoon at the beach.'),
  ('en', 'Library', 'A place where books are kept and lent.', 'She studies at the public library.'),
  ('en', 'Volcano', 'A mountain that can spew lava.', 'The volcano woke up after a hundred years.'),
  ('en', 'Cowgirl', 'A woman who herds cattle; also an intimate position with one partner on top.', 'The cowgirl rode across the ranch.'),
  ('en', 'Doggy style', 'An intimate position where one partner is on all fours.', 'The magazine quiz mentioned doggy style.'),
  ('en', 'Missionary', 'The classic face-to-face intimate position; also a person sent on a religious mission.', 'The missionary went to teach in the village.'),
  ('en', 'Sixty-nine', 'The number 69; also a head-to-toe intimate position.', 'Sixty-nine is our table number.'),
  ('en', 'Anal sex', 'Sexual intercourse involving the anus.', 'The class covered anal sex and consent.'),
  ('en', 'Blowjob', 'Oral intimate caress performed on a man.', 'The documentary talked about it frankly.'),
  ('en', 'Bondage', 'Tying up a partner, with their agreement.', 'The film mentioned bondage with humour.'),
  ('en', 'Cunnilingus', 'Oral intimate caress performed on a woman.', 'The sex-ed book defined cunnilingus.'),
  ('en', 'Masturbation', 'Giving yourself pleasure.', 'The doctor said masturbation is normal.'),
  ('en', 'Orgy', 'A party given over to every excess.', 'An orgy of cakes at teatime!'),
  ('en', 'Swinging', 'Couples swapping partners.', 'The report was about swinging.'),
  ('en', 'Threesome', 'An intimate moment with three people.', 'The series mentions a threesome.'),
  ('en', 'Bubble bath', 'A hot bath full of scented foam.', 'Nothing beats a bubble bath after a hike.'),
  ('en', 'Massage', 'Pressing and rubbing muscles to relax them.', 'A shoulder massage after work.'),
  ('en', 'Dominatrix', 'A woman who likes to take control, notably in intimacy.', 'She plays a dominatrix in the play.'),
  ('en', 'Date', 'A romantic meeting; also a sweet fruit or a day of the calendar.', 'She has a date tonight.'),
  ('en', 'Friend zone', 'Staying ‘just friends’ with someone you fancy.', 'He has been stuck in the friend zone for two years.'),
  ('en', 'Ghosting', 'Disappearing without warning and no longer replying.', 'After three dates, he started ghosting her.'),
  ('en', 'Rejection', 'A refusal of a romantic advance.', 'He took the rejection with a smile.'),
  ('en', 'Sext', 'A sexual message or photo sent by phone.', 'Never send a sext without the other person’s consent.'),
  ('en', 'Erotic film', 'A film about desire and sensuality.', 'The erotic film was on late at night.'),
  ('en', 'Pole dancing', 'Acrobatic dancing around a vertical pole.', 'She takes pole dancing classes to stay fit.'),
  ('en', 'Striptease', 'A show where someone slowly undresses.', 'As a joke he did a fake striptease in a jumper.'),
  ('en', 'Submarine', 'A boat that travels underwater.', 'The submarine rises to the surface.')
) AS d(language, word, definition, example)
WHERE gc.game_id = 'word-guess' AND gc.source = 'built_in' AND gc.language = d.language AND gc.payload ->> 'text' = d.word;

CREATE OR REPLACE FUNCTION public.prepare_word_internal (
  p_payload jsonb, p_ends_at timestamptz, OUT public_data jsonb, OUT secret_data jsonb
)
  LANGUAGE plpgsql
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_word text := p_payload ->> 'text';
  v_hints jsonb;
  v_times jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_object('kind', kind, 'text', hint) ORDER BY progress),
         jsonb_agg(now() + (p_ends_at - now()) * progress ORDER BY progress)
  INTO v_hints, v_times
  FROM (VALUES
    (0.15::float8, 'mask', regexp_replace(v_word, '[^ ’''-]', '_', 'g')),
    (0.35, 'clue', p_payload #>> '{clues,0}'),
    (0.50, 'mask', left(v_word, 1) || regexp_replace(substr(v_word, 2), '[^ ’''-]', '_', 'g')),
    (0.65, 'clue', p_payload #>> '{clues,1}'),
    (0.80, 'mask', (
      SELECT string_agg(CASE WHEN position % 2 = 1 OR letter IN (' ', '’', '''', '-') THEN letter ELSE '_' END, '' ORDER BY position)
      FROM regexp_split_to_table(v_word, '') WITH ORDINALITY AS letters(letter, position)
    ))
  ) AS plan(progress, kind, hint)
  WHERE hint IS NOT NULL;

  public_data := jsonb_build_object(
    'category', p_payload ->> 'category', 'hints', '[]'::jsonb, 'hint_times', v_times, 'clues', '[]'::jsonb);
  -- Définition et exemple : secrets jusqu'à la révélation, comme le mot.
  secret_data := jsonb_build_object('word', v_word, 'hints', v_hints)
    || jsonb_strip_nulls(jsonb_build_object('definition', p_payload ->> 'definition', 'example', p_payload ->> 'example'));
END;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Présentiel : réponses à voix haute et votes à main levée
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.mark_found_aloud (p_round_id uuid, p_member_id uuid, p_found boolean)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_mode text;
  v_presenter uuid;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id NOT IN ('photo-mystery', 'music-quiz', 'best-friends-quiz') THEN
    RAISE EXCEPTION 'Ce jeu ne se joue pas avec des réponses à voix haute.';
  END IF;
  SELECT play_mode INTO v_mode FROM public.rooms WHERE id = c.room_id;
  IF v_mode <> 'in_person' THEN
    RAISE EXCEPTION 'Les réponses à voix haute sont réservées aux salles en présentiel.';
  END IF;
  IF NOT c.is_host AND NOT (c.is_player AND c.game_id IN ('photo-mystery', 'best-friends-quiz')) THEN
    RAISE EXCEPTION 'Seul l’hôte ou le joueur désigné peut noter les bonnes réponses.';
  END IF;
  IF c.status NOT IN ('active', 'locked') OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche est déjà terminée.';
  END IF;
  SELECT current_player_id INTO v_presenter FROM public.game_rounds WHERE id = p_round_id;
  IF c.game_id = 'photo-mystery' AND p_member_id = v_presenter THEN
    RAISE EXCEPTION 'Le joueur désigné ne devine pas sa propre photo.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.room_members WHERE id = p_member_id AND room_id = c.room_id AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Le joueur choisi ne participe pas à cette salle.';
  END IF;

  INSERT INTO public.game_answers (round_id, member_id, answer_text, answer_data)
  VALUES (p_round_id, p_member_id, NULL, jsonb_build_object('found_aloud', p_found))
  ON CONFLICT (round_id, member_id) DO UPDATE
  SET answer_data = public.game_answers.answer_data || jsonb_build_object('found_aloud', p_found), updated_at = now();

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('found_aloud', (
    SELECT COALESCE(jsonb_agg(member_id ORDER BY updated_at), '[]'::jsonb)
    FROM public.game_answers
    WHERE round_id = p_round_id AND (answer_data ->> 'found_aloud')::boolean
  ))
  WHERE id = p_round_id;
  PERFORM public.record_participation_internal(p_round_id, false);
END;
$function$;

-- Vote à main levée : pour un joueur désigné, la liste exacte de celles et ceux qui ont levé la main.
CREATE FUNCTION public.record_hand_votes (p_round_id uuid, p_target_member_id uuid, p_voter_ids uuid[])
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_mode text;
  v_voters uuid[] := ARRAY(SELECT DISTINCT unnest(COALESCE(p_voter_ids, '{}')));
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'most-likely' THEN
    RAISE EXCEPTION 'Ce jeu ne permet pas les votes.';
  END IF;
  IF NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut enregistrer le vote du groupe.';
  END IF;
  SELECT play_mode INTO v_mode FROM public.rooms WHERE id = c.room_id;
  IF v_mode <> 'in_person' THEN
    RAISE EXCEPTION 'Le vote à main levée est réservé aux salles en présentiel.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Les votes sont fermés pour cette manche.';
  END IF;
  IF p_target_member_id = ANY (v_voters) THEN
    RAISE EXCEPTION 'Un joueur ne peut pas voter pour lui-même.';
  END IF;
  IF (SELECT count(*) FROM public.room_members
      WHERE room_id = c.room_id AND status = 'active' AND (id = p_target_member_id OR id = ANY (v_voters)))
     <> cardinality(v_voters) + 1 THEN
    RAISE EXCEPTION 'Le joueur choisi ne participe pas à cette salle.';
  END IF;

  DELETE FROM public.game_votes
  WHERE round_id = p_round_id AND target_member_id = p_target_member_id AND NOT voter_member_id = ANY (v_voters);
  INSERT INTO public.game_votes (round_id, voter_member_id, target_member_id)
  SELECT p_round_id, voter, p_target_member_id FROM unnest(v_voters) AS voter
  ON CONFLICT (round_id, voter_member_id) DO UPDATE
  SET target_member_id = EXCLUDED.target_member_id, created_at = now();
  UPDATE public.game_rounds SET round_data = round_data || '{"hand_vote": true}'::jsonb WHERE id = p_round_id;
  PERFORM public.record_participation_internal(p_round_id, true);
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. DANS LE MILLE
-- ---------------------------------------------------------------------------
INSERT INTO public.game_catalog (id, mode, min_players, max_players, max_rounds, sort_order)
VALUES ('dans-le-mille', 'collective', 4, 30, 30, 13);

INSERT INTO public.game_content (game_id, content_type, language, payload)
VALUES
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Anchor', 'label', 'Ancre')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Anchor', 'label', 'Anchor')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Apple', 'label', 'Pomme')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Apple', 'label', 'Apple')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Baby', 'label', 'Bébé')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Baby', 'label', 'Baby')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Bike', 'label', 'Vélo')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Bike', 'label', 'Bike')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Bird', 'label', 'Oiseau')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Bird', 'label', 'Bird')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Bomb', 'label', 'Bombe')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Bomb', 'label', 'Bomb')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Bone', 'label', 'Os')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Bone', 'label', 'Bone')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'BookOpen', 'label', 'Livre')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'BookOpen', 'label', 'Book')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Brain', 'label', 'Cerveau')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Brain', 'label', 'Brain')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Bug', 'label', 'Insecte')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Bug', 'label', 'Bug')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Cake', 'label', 'Gâteau')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Cake', 'label', 'Cake')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Camera', 'label', 'Appareil photo')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Camera', 'label', 'Camera')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Candy', 'label', 'Bonbon')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Candy', 'label', 'Candy')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Car', 'label', 'Voiture')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Car', 'label', 'Car')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Carrot', 'label', 'Carotte')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Carrot', 'label', 'Carrot')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Castle', 'label', 'Château')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Castle', 'label', 'Castle')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Cat', 'label', 'Chat')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Cat', 'label', 'Cat')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Cherry', 'label', 'Cerises')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Cherry', 'label', 'Cherries')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Church', 'label', 'Église')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Church', 'label', 'Church')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Clock', 'label', 'Horloge')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Clock', 'label', 'Clock')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Cloud', 'label', 'Nuage')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Cloud', 'label', 'Cloud')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Coffee', 'label', 'Café')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Coffee', 'label', 'Coffee')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Compass', 'label', 'Boussole')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Compass', 'label', 'Compass')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Crown', 'label', 'Couronne')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Crown', 'label', 'Crown')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Diamond', 'label', 'Diamant')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Diamond', 'label', 'Diamond')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Dice5', 'label', 'Dé')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Dice5', 'label', 'Die')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Dog', 'label', 'Chien')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Dog', 'label', 'Dog')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Drum', 'label', 'Tambour')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Drum', 'label', 'Drum')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Egg', 'label', 'Œuf')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Egg', 'label', 'Egg')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Eye', 'label', 'Œil')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Eye', 'label', 'Eye')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Feather', 'label', 'Plume')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Feather', 'label', 'Feather')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Fish', 'label', 'Poisson')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Fish', 'label', 'Fish')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Flame', 'label', 'Flamme')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Flame', 'label', 'Flame')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Flower', 'label', 'Fleur')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Flower', 'label', 'Flower')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Footprints', 'label', 'Empreintes')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Footprints', 'label', 'Footprints')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Gem', 'label', 'Pierre précieuse')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Gem', 'label', 'Gem')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Ghost', 'label', 'Fantôme')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Ghost', 'label', 'Ghost')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Gift', 'label', 'Cadeau')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Gift', 'label', 'Gift')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Glasses', 'label', 'Lunettes')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Glasses', 'label', 'Glasses')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Guitar', 'label', 'Guitare')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Guitar', 'label', 'Guitar')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Hammer', 'label', 'Marteau')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Hammer', 'label', 'Hammer')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Hand', 'label', 'Main')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Hand', 'label', 'Hand')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Headphones', 'label', 'Casque audio')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Headphones', 'label', 'Headphones')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Heart', 'label', 'Cœur')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Heart', 'label', 'Heart')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'House', 'label', 'Maison')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'House', 'label', 'House')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'IceCreamCone', 'label', 'Glace')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'IceCreamCone', 'label', 'Ice cream')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Key', 'label', 'Clé')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Key', 'label', 'Key')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Lamp', 'label', 'Lampe')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Lamp', 'label', 'Lamp')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Leaf', 'label', 'Feuille')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Leaf', 'label', 'Leaf')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Lightbulb', 'label', 'Ampoule')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Lightbulb', 'label', 'Light bulb')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Lock', 'label', 'Cadenas')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Lock', 'label', 'Padlock')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Magnet', 'label', 'Aimant')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Magnet', 'label', 'Magnet')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Map', 'label', 'Carte')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Map', 'label', 'Map')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Medal', 'label', 'Médaille')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Medal', 'label', 'Medal')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Mic', 'label', 'Micro')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Mic', 'label', 'Microphone')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Moon', 'label', 'Lune')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Moon', 'label', 'Moon')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Mountain', 'label', 'Montagne')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Mountain', 'label', 'Mountain')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Music', 'label', 'Note de musique')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Music', 'label', 'Music note')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Palette', 'label', 'Palette')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Palette', 'label', 'Palette')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'PawPrint', 'label', 'Patte')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'PawPrint', 'label', 'Paw print')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Pizza', 'label', 'Pizza')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Pizza', 'label', 'Pizza')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Plane', 'label', 'Avion')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Plane', 'label', 'Plane')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Puzzle', 'label', 'Puzzle')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Puzzle', 'label', 'Puzzle')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Rabbit', 'label', 'Lapin')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Rabbit', 'label', 'Rabbit')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Rocket', 'label', 'Fusée')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Rocket', 'label', 'Rocket')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Sailboat', 'label', 'Voilier')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Sailboat', 'label', 'Sailboat')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Scissors', 'label', 'Ciseaux')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Scissors', 'label', 'Scissors')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Shell', 'label', 'Coquillage')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Shell', 'label', 'Shell')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Shield', 'label', 'Bouclier')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Shield', 'label', 'Shield')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Ship', 'label', 'Bateau')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Ship', 'label', 'Ship')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Shirt', 'label', 'Chemise')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Shirt', 'label', 'Shirt')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Skull', 'label', 'Crâne')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Skull', 'label', 'Skull')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Snail', 'label', 'Escargot')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Snail', 'label', 'Snail')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Snowflake', 'label', 'Flocon')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Snowflake', 'label', 'Snowflake')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Sprout', 'label', 'Pousse')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Sprout', 'label', 'Sprout')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Star', 'label', 'Étoile')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Star', 'label', 'Star')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Sun', 'label', 'Soleil')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Sun', 'label', 'Sun')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Sword', 'label', 'Épée')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Sword', 'label', 'Sword')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Tent', 'label', 'Tente')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Tent', 'label', 'Tent')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Train', 'label', 'Train')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Train', 'label', 'Train')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'TreePine', 'label', 'Sapin')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'TreePine', 'label', 'Pine tree')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Trophy', 'label', 'Trophée')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Trophy', 'label', 'Trophy')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Turtle', 'label', 'Tortue')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Turtle', 'label', 'Turtle')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Umbrella', 'label', 'Parapluie')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Umbrella', 'label', 'Umbrella')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Wand', 'label', 'Baguette magique')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Wand', 'label', 'Magic wand')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Watch', 'label', 'Montre')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Watch', 'label', 'Watch')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Waves', 'label', 'Vagues')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Waves', 'label', 'Waves')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Wine', 'label', 'Vin')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Wine', 'label', 'Wine')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Zap', 'label', 'Éclair')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Zap', 'label', 'Lightning')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Telescope', 'label', 'Télescope')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Telescope', 'label', 'Telescope')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Tractor', 'label', 'Tracteur')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Tractor', 'label', 'Tractor')),
  ('dans-le-mille', 'image', 'fr', jsonb_build_object('icon', 'Volleyball', 'label', 'Ballon')),
  ('dans-le-mille', 'image', 'en', jsonb_build_object('icon', 'Volleyball', 'label', 'Ball'));

-- Une partie : équipes tirées au sort, un maître par équipe, 20 images et leur répartition secrète.
CREATE FUNCTION public.prepare_dlm_internal (
  p_room_id uuid, p_session_game_id uuid, OUT public_data jsonb, OUT secret_data jsonb
)
  LANGUAGE plpgsql
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_members text[];
  v_lavender text[];
  v_rose text[];
  v_first text := CASE WHEN random() < 0.5 THEN 'lavender' ELSE 'rose' END;
  v_second text;
  v_language text;
  v_cards jsonb;
  v_key jsonb;
BEGIN
  v_second := CASE WHEN v_first = 'lavender' THEN 'rose' ELSE 'lavender' END;
  SELECT array_agg(id::text ORDER BY random()) INTO v_members
  FROM public.room_members WHERE room_id = p_room_id AND status = 'active';
  IF COALESCE(cardinality(v_members), 0) < 4 THEN
    RAISE EXCEPTION 'Il faut au moins 4 joueurs pour DANS LE MILLE.';
  END IF;
  SELECT array_agg(m ORDER BY i) FILTER (WHERE i % 2 = 1), array_agg(m ORDER BY i) FILTER (WHERE i % 2 = 0)
  INTO v_lavender, v_rose
  FROM unnest(v_members) WITH ORDINALITY AS u(m, i);
  SELECT language INTO v_language FROM public.rooms WHERE id = p_room_id;

  -- Les images déjà vues dans ce jeu passent en dernier.
  WITH picked AS (
    SELECT gc.payload, row_number() OVER () AS n
    FROM (
      SELECT payload FROM public.game_content gc
      WHERE gc.game_id = 'dans-le-mille' AND gc.source = 'built_in' AND gc.is_active AND gc.language = v_language
      ORDER BY EXISTS (
        SELECT 1 FROM public.game_rounds gr, jsonb_array_elements(gr.round_data -> 'cards') AS card
        WHERE gr.session_game_id = p_session_game_id AND card ->> 'icon' = gc.payload ->> 'icon'
      ), random()
      LIMIT 20
    ) AS gc
  ), colors AS (
    SELECT color, row_number() OVER (ORDER BY random()) AS n
    FROM unnest(array_fill(v_first, ARRAY[8]) || array_fill(v_second, ARRAY[7])
                || array_fill('neutral'::text, ARRAY[4]) || ARRAY['danger']) AS color
  )
  SELECT jsonb_agg(jsonb_build_object('icon', p.payload ->> 'icon', 'label', p.payload ->> 'label') ORDER BY p.n),
         jsonb_agg(to_jsonb(k.color) ORDER BY p.n)
  INTO v_cards, v_key
  FROM picked p JOIN colors k USING (n);
  IF jsonb_array_length(COALESCE(v_cards, '[]'::jsonb)) < 20 THEN
    RAISE EXCEPTION 'Pas assez d’images pour une partie.';
  END IF;

  public_data := jsonb_build_object(
    'phase', 'clue', 'starting', v_first, 'turn', v_first,
    'teams', jsonb_build_object('lavender', to_jsonb(v_lavender), 'rose', to_jsonb(v_rose)),
    'masters', jsonb_build_object('lavender', v_lavender[1], 'rose', v_rose[1]),
    'cards', v_cards,
    'revealed', (SELECT jsonb_agg(NULL::text) FROM generate_series(1, 20)),
    'remaining', jsonb_build_object(v_first, 8, v_second, 7),
    'clue', NULL, 'guesses_left', 0, 'log', '[]'::jsonb, 'version', 0);
  secret_data := jsonb_build_object('key', v_key);
END;
$function$;

CREATE FUNCTION public.dlm_finish_internal (p_round_id uuid, p_winner text, p_reason text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
BEGIN
  UPDATE public.game_rounds
  SET status = 'revealed', revealed_at = now(), finished_at = now(),
      round_data = round_data || jsonb_build_object(
        'phase', 'revealed', 'winner', p_winner, 'reason', p_reason, 'key', secret_data -> 'key',
        'version', COALESCE((round_data ->> 'version')::integer, 0) + 1)
  WHERE id = p_round_id;
END;
$function$;

CREATE FUNCTION public.dlm_switch_internal (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
BEGIN
  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object(
        'phase', 'clue', 'clue', NULL, 'guesses_left', 0,
        'turn', CASE WHEN round_data ->> 'turn' = 'lavender' THEN 'rose' ELSE 'lavender' END,
        'version', COALESCE((round_data ->> 'version')::integer, 0) + 1)
  WHERE id = p_round_id;
END;
$function$;

-- Contexte commun : équipe et rôle du joueur. Un maître parti est remplacé par
-- le premier coéquipier encore là ; une équipe vide perd la partie.
CREATE FUNCTION public.dlm_context_internal (p_round_id uuid)
  RETURNS TABLE (
    room_id uuid, member_id uuid, is_host boolean, status text, is_open boolean,
    round_data jsonb, secret_data jsonb, team text, is_master boolean
  )
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
#variable_conflict use_column
DECLARE
  c record;
  v_round public.game_rounds;
  v_team text;
  v_master text;
  v_masters jsonb;
  v_changed boolean := false;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'dans-le-mille' THEN
    RAISE EXCEPTION 'Cette action est réservée à DANS LE MILLE.';
  END IF;

  IF c.status = 'active' AND c.is_open THEN
    v_masters := c.round_data -> 'masters';
    FOREACH v_team IN ARRAY ARRAY['lavender', 'rose'] LOOP
      IF NOT EXISTS (
        SELECT 1 FROM public.room_members WHERE id = (v_masters ->> v_team)::uuid AND status = 'active'
      ) THEN
        SELECT m INTO v_master
        FROM jsonb_array_elements_text(c.round_data -> 'teams' -> v_team) WITH ORDINALITY AS t(m, i)
        WHERE EXISTS (SELECT 1 FROM public.room_members WHERE id = m::uuid AND status = 'active')
        ORDER BY i LIMIT 1;
        IF v_master IS NULL THEN
          PERFORM public.dlm_finish_internal(p_round_id,
            CASE WHEN v_team = 'lavender' THEN 'rose' ELSE 'lavender' END, 'forfeit');
          v_changed := false;
          EXIT;
        END IF;
        v_masters := jsonb_set(v_masters, ARRAY[v_team], to_jsonb(v_master));
        v_changed := true;
      END IF;
    END LOOP;
    IF v_changed THEN
      UPDATE public.game_rounds gr
      SET round_data = gr.round_data || jsonb_build_object('masters', v_masters,
        'version', COALESCE((gr.round_data ->> 'version')::integer, 0) + 1)
      WHERE gr.id = p_round_id;
    END IF;
  END IF;

  SELECT * INTO v_round FROM public.game_rounds WHERE id = p_round_id;
  v_team := CASE
    WHEN (v_round.round_data -> 'teams' -> 'lavender') ? c.member_id::text THEN 'lavender'
    WHEN (v_round.round_data -> 'teams' -> 'rose') ? c.member_id::text THEN 'rose'
  END;
  RETURN QUERY SELECT c.room_id, c.member_id, c.is_host, v_round.status,
    c.is_open AND v_round.status = 'active', v_round.round_data, v_round.secret_data, v_team,
    v_team IS NOT NULL AND v_round.round_data -> 'masters' ->> v_team = c.member_id::text;
END;
$function$;

-- La grille secrète : pour les maîtres pendant la partie, pour tous à la fin.
CREATE FUNCTION public.get_dlm_key (p_round_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.dlm_context_internal(p_round_id);
  IF NOT c.is_master AND c.status <> 'revealed' THEN
    RAISE EXCEPTION 'Seuls les maîtres du jeu voient la grille secrète.';
  END IF;
  RETURN c.secret_data -> 'key';
END;
$function$;

-- Le maître de l'équipe dont c'est le tour donne un indice : un mot et un nombre.
CREATE FUNCTION public.give_dlm_clue (p_round_id uuid, p_word text, p_number integer)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_mode text;
  v_word text := NULLIF(regexp_replace(trim(COALESCE(p_word, '')), '\s+', ' ', 'g'), '');
BEGIN
  SELECT * INTO c FROM public.dlm_context_internal(p_round_id);
  IF NOT c.is_open OR c.round_data ->> 'phase' <> 'clue' THEN
    RAISE EXCEPTION 'Ce n’est pas le moment de donner un indice.';
  END IF;
  IF NOT c.is_master OR c.team IS DISTINCT FROM c.round_data ->> 'turn' THEN
    RAISE EXCEPTION 'Seul le maître de l’équipe dont c’est le tour donne l’indice.';
  END IF;
  IF p_number IS NULL OR p_number < 1 OR p_number > 8 THEN
    RAISE EXCEPTION 'Le nombre doit être compris entre 1 et 8.';
  END IF;
  SELECT play_mode INTO v_mode FROM public.rooms WHERE id = c.room_id;
  IF v_word IS NULL AND v_mode = 'online' THEN
    RAISE EXCEPTION 'Écris ton indice : un seul mot.';
  END IF;
  IF v_word IS NOT NULL AND (char_length(v_word) > 30 OR v_word ~ '\s') THEN
    RAISE EXCEPTION 'L’indice tient en un seul mot (30 caractères au plus).';
  END IF;
  IF v_word IS NOT NULL AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(c.round_data -> 'cards') WITH ORDINALITY AS card(v, i)
    WHERE (c.round_data -> 'revealed' ->> (i - 1)::integer) IS NULL
      AND public.normalize_answer_internal(card.v ->> 'label') = public.normalize_answer_internal(v_word)
  ) THEN
    RAISE EXCEPTION 'L’indice ne peut pas être le nom d’une image de la grille.';
  END IF;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object(
        'phase', 'guess', 'guesses_left', p_number + 1,
        'clue', jsonb_build_object('word', v_word, 'number', p_number, 'team', c.team, 'spoken', v_word IS NULL),
        'log', COALESCE(round_data -> 'log', '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
          'team', c.team, 'word', v_word, 'number', p_number, 'picks', '[]'::jsonb)),
        'version', COALESCE((round_data ->> 'version')::integer, 0) + 1)
  WHERE id = p_round_id;
END;
$function$;

-- Un joueur de l'équipe dont c'est le tour retourne une image (l'hôte peut le faire pour elle).
CREATE FUNCTION public.pick_dlm_card (p_round_id uuid, p_index integer)
  RETURNS text
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_turn text;
  v_other text;
  v_color text;
  v_left integer;
  v_remaining integer;
  v_log jsonb;
BEGIN
  SELECT * INTO c FROM public.dlm_context_internal(p_round_id);
  IF NOT c.is_open OR c.round_data ->> 'phase' <> 'guess' THEN
    RAISE EXCEPTION 'Attends l’indice de ton maître du jeu.';
  END IF;
  v_turn := c.round_data ->> 'turn';
  v_other := CASE WHEN v_turn = 'lavender' THEN 'rose' ELSE 'lavender' END;
  IF c.is_master THEN
    RAISE EXCEPTION 'Le maître du jeu ne choisit pas les images.';
  END IF;
  IF c.team IS DISTINCT FROM v_turn AND NOT c.is_host THEN
    RAISE EXCEPTION 'Ce n’est pas le tour de ton équipe.';
  END IF;
  IF p_index IS NULL OR p_index < 0 OR p_index > 19 THEN
    RAISE EXCEPTION 'Image introuvable.';
  END IF;
  IF (c.round_data -> 'revealed' ->> p_index) IS NOT NULL THEN
    RAISE EXCEPTION 'Cette image est déjà retournée.';
  END IF;

  v_color := c.secret_data -> 'key' ->> p_index;
  v_log := c.round_data -> 'log';
  v_log := jsonb_set(v_log, ARRAY[(jsonb_array_length(v_log) - 1)::text, 'picks'],
    (v_log -> -1 -> 'picks') || jsonb_build_array(jsonb_build_object('index', p_index, 'color', v_color, 'by', c.member_id)));
  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object(
        'revealed', jsonb_set(round_data -> 'revealed', ARRAY[p_index::text], to_jsonb(v_color)),
        'log', v_log,
        'version', COALESCE((round_data ->> 'version')::integer, 0) + 1)
  WHERE id = p_round_id;

  IF v_color = 'danger' THEN
    PERFORM public.dlm_finish_internal(p_round_id, v_other, 'danger');
    RETURN v_color;
  END IF;
  IF v_color IN ('lavender', 'rose') THEN
    v_remaining := (c.round_data -> 'remaining' ->> v_color)::integer - 1;
    UPDATE public.game_rounds
    SET round_data = jsonb_set(round_data, ARRAY['remaining', v_color], to_jsonb(v_remaining))
    WHERE id = p_round_id;
    IF v_remaining = 0 THEN
      PERFORM public.dlm_finish_internal(p_round_id, v_color, 'all_found');
      RETURN v_color;
    END IF;
  END IF;

  IF v_color = v_turn THEN
    v_left := (c.round_data ->> 'guesses_left')::integer - 1;
    IF v_left > 0 THEN
      UPDATE public.game_rounds SET round_data = round_data || jsonb_build_object('guesses_left', v_left)
      WHERE id = p_round_id;
      RETURN v_color;
    END IF;
  END IF;
  PERFORM public.dlm_switch_internal(p_round_id);
  RETURN v_color;
END;
$function$;

-- L'équipe s'arrête là ; l'hôte peut aussi passer le tour d'une équipe bloquée.
CREATE FUNCTION public.end_dlm_turn (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.dlm_context_internal(p_round_id);
  IF NOT c.is_open THEN
    RAISE EXCEPTION 'Cette partie est terminée.';
  END IF;
  IF NOT c.is_host AND NOT (
    c.round_data ->> 'phase' = 'guess' AND c.team = c.round_data ->> 'turn' AND NOT c.is_master
  ) THEN
    RAISE EXCEPTION 'Seule l’équipe dont c’est le tour peut s’arrêter.';
  END IF;
  PERFORM public.dlm_switch_internal(p_round_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.start_next_round (p_session_game_id uuid)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_game public.game_session_games;
  v_room_id uuid;
  v_host_id uuid;
  v_session_status text;
  v_round_number integer;
  v_player_id uuid;
  v_content public.game_content;
  v_public jsonb := '{}'::jsonb;
  v_secret jsonb := '{}'::jsonb;
  v_round_id uuid;
  v_ends_at timestamptz;
BEGIN
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;

  SELECT r.id, r.host_id, s.status INTO v_room_id, v_host_id, v_session_status
  FROM public.game_sessions s JOIN public.rooms r ON r.id = s.room_id
  WHERE s.id = v_game.session_id;

  IF v_host_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Seul l’hôte peut démarrer une manche.';
  END IF;
  IF v_session_status <> 'active' OR v_game.status <> 'active' THEN
    RAISE EXCEPTION 'Le jeu ou la session n’est pas actif.';
  END IF;
  IF v_game.game_id = 'killer' THEN
    RAISE EXCEPTION 'Le Killer se joue sans manches.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.game_rounds
    WHERE session_game_id = p_session_game_id AND status IN ('ready', 'active', 'locked')
  ) THEN
    RAISE EXCEPTION 'La manche précédente doit être terminée.';
  END IF;

  SELECT COALESCE(MAX(round_number), 0) + 1 INTO v_round_number
  FROM public.game_rounds WHERE session_game_id = p_session_game_id;
  IF v_round_number > v_game.round_count THEN
    RAISE EXCEPTION 'Toutes les manches de ce jeu ont été jouées.';
  END IF;

  -- Rotation équitable : le moins désigné dans ce jeu, puis dans la soirée.
  IF v_game.game_id IN ('photo-mystery', 'lucky-wheel', 'word-guess', 'best-friends-quiz', 'truth-or-dare', 'two-truths-one-lie') THEN
    SELECT rm.id INTO v_player_id
    FROM public.room_members rm
    LEFT JOIN public.game_rounds gr ON gr.current_player_id = rm.id
    WHERE rm.room_id = v_room_id AND rm.status = 'active'
    GROUP BY rm.id, rm.joined_at
    ORDER BY count(gr.id) FILTER (WHERE gr.session_game_id = p_session_game_id),
             count(gr.id), rm.joined_at, rm.id
    LIMIT 1;
  END IF;

  IF v_game.game_id IN ('never-have-i-ever', 'most-likely', 'best-friends-quiz', 'word-guess', 'music-quiz', 'impostor', 'two-truths-one-lie') THEN
    v_content := public.pick_content_internal(p_session_game_id);
  END IF;

  CASE v_game.game_id
    WHEN 'never-have-i-ever' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text', 'level', v_content.difficulty);
    WHEN 'most-likely', 'best-friends-quiz' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text');
    WHEN 'word-guess' THEN
      v_ends_at := now() + make_interval(secs => (v_game.settings ->> 'duration')::integer);
      SELECT word.public_data, word.secret_data INTO v_public, v_secret
      FROM public.prepare_word_internal(v_content.payload, v_ends_at) AS word;
      v_public := v_public || jsonb_build_object(
        'passes_left', (v_game.settings ->> 'max_passes')::integer, 'ends_at', v_ends_at);
    WHEN 'music-quiz' THEN
      IF v_content.content_type = 'song' THEN
        SELECT song.public_data, song.secret_data INTO v_public, v_secret
        FROM public.prepare_song_internal(
          v_content.payload, now() + make_interval(secs => (v_game.settings ->> 'duration')::integer),
          v_content.language) AS song;
      ELSE
        v_secret := jsonb_build_object('title', v_content.payload ->> 'title', 'artist', v_content.payload ->> 'artist');
        v_public := jsonb_build_object('melody', v_content.payload ->> 'melody', 'tempo', v_content.payload -> 'tempo');
      END IF;
    WHEN 'lucky-wheel' THEN
      v_public := jsonb_build_object(
        'categories', v_game.settings -> 'categories', 'spins', 0,
        'respins_left', COALESCE((v_game.settings ->> 'max_respins')::integer, 0));
    WHEN 'impostor' THEN
      SELECT card.public_data, card.secret_data INTO v_public, v_secret
      FROM public.prepare_impostor_internal(v_room_id, v_game.settings, v_content.payload) AS card;
    WHEN 'two-truths-one-lie' THEN
      v_public := jsonb_build_object('phase', 'writing', 'theme', v_content.payload ->> 'text');
    WHEN 'werewolf' THEN
      SELECT roles.public_data, roles.secret_data INTO v_public, v_secret
      FROM public.prepare_werewolf_internal(v_room_id, v_game.settings) AS roles;
    WHEN 'dans-le-mille' THEN
      SELECT grid.public_data, grid.secret_data INTO v_public, v_secret
      FROM public.prepare_dlm_internal(v_room_id, p_session_game_id) AS grid;
    WHEN 'truth-or-dare' THEN
      v_public := jsonb_build_object('replacements_left', (v_game.settings ->> 'max_replacements')::integer);
    ELSE
      v_public := jsonb_build_object('stage', 0);
  END CASE;
  IF v_content.is_adult THEN
    v_public := v_public || jsonb_build_object('level', v_content.difficulty);
  END IF;

  -- « ready » : le présentateur de Photo Mystère prépare encore son image.
  INSERT INTO public.game_rounds (
    session_game_id, round_number, status, current_player_id, content_id,
    used_content_ids, round_data, secret_data, started_at
  )
  VALUES (
    p_session_game_id, v_round_number,
    CASE WHEN v_game.game_id = 'photo-mystery' THEN 'ready' ELSE 'active' END,
    v_player_id, v_content.id,
    CASE WHEN v_content.id IS NULL THEN '{}'::uuid[] ELSE ARRAY[v_content.id] END,
    v_public || '{"answered": []}'::jsonb, v_secret,
    CASE WHEN v_game.game_id = 'photo-mystery' THEN NULL ELSE now() END
  )
  RETURNING id INTO v_round_id;
  RETURN v_round_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.lock_round (p_round_id uuid)
  RETURNS public.game_rounds
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_round public.game_rounds;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF NOT c.is_host AND NOT (c.is_player AND c.game_id IN ('photo-mystery', 'word-guess')) THEN
    RAISE EXCEPTION 'Seul l’hôte peut verrouiller cette manche.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est pas active.';
  END IF;
  -- Les jeux à phases avancent par leurs propres commandes.
  IF c.game_id IN ('impostor', 'two-truths-one-lie', 'werewolf', 'dans-le-mille') THEN
    RAISE EXCEPTION 'Ce jeu avance par étapes, sans verrouillage.';
  END IF;

  UPDATE public.game_rounds SET status = 'locked', locked_at = now()
  WHERE id = p_round_id RETURNING * INTO v_round;
  v_round.secret_data := '{}';
  v_round.used_content_ids := '{}';
  RETURN v_round;
END;
$function$;

DO $$
DECLARE
  f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.mark_found_aloud(uuid, uuid, boolean)',
    'public.record_hand_votes(uuid, uuid, uuid[])',
    'public.get_dlm_key(uuid)',
    'public.give_dlm_clue(uuid, text, integer)',
    'public.pick_dlm_card(uuid, integer)',
    'public.end_dlm_turn(uuid)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
  FOREACH f IN ARRAY ARRAY[
    'public.prepare_dlm_internal(uuid, uuid)',
    'public.dlm_finish_internal(uuid, text, text)',
    'public.dlm_switch_internal(uuid)',
    'public.dlm_context_internal(uuid)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;
END;
$$;

COMMIT;
