classdef (Abstract) gpsLib

    methods (Static = true)
        %-----------------------------------------------------------------%
        function path = path()
            path = fileparts(mfilename('fullpath'));
        end

        %-----------------------------------------------------------------%
        function [IBGE, msgError] = checkIfIBGEIsGlobal()
            global IBGE
            msgError = '';

            try
                if isempty(IBGE)
                    load(fullfile(gpsLib.path(), 'resources', 'IBGE.mat'), 'IBGE');
                end
            catch ME
                msgError = ME.message;
            end
        end

        %-----------------------------------------------------------------%
        function [cityName, Latitude, Longitude] = findCityCoordinates(cityName)
            IBGE = gpsLib.checkIfIBGEIsGlobal();
            
            idx = find(strcmpi(IBGE.City, cityName));
            if ~isempty(idx)
                cityName  = IBGE.City{idx};
                Latitude  = IBGE.Latitude(idx);
                Longitude = IBGE.Longitude(idx);
            else
                cityName      = '';
                Latitude  = [];
                Longitude = [];
            end
        end

        %-----------------------------------------------------------------%
        function [cityName, cityDistance, cityInfo] = findNearestCity(refPoint, method, varargin)
            arguments
                refPoint struct % struct('Latitude', {}, 'Longitude', {})
                method   {mustBeMember(method, {'API/IBGE', 'API', 'IBGE'})} = 'API/IBGE'
            end

            arguments (Repeating)
                varargin
            end

            isRefPointInBrazil = gpsLib.isRefPointInBrazil(refPoint);
            if ~isRefPointInBrazil
                method = 'API';
                IBGE = [];
            else
                IBGE = gpsLib.checkIfIBGEIsGlobal();
            end
            
            switch method
                case 'API/IBGE'
                    [cityName, cityDistance, cityInfo] = gpsLib.findNearestCity(refPoint, 'API');
                
                    if isempty(cityName) || (cityDistance == -1) || isempty(cityInfo)
                        [cityName, cityDistance, cityInfo] = gpsLib.findNearestCity(refPoint, 'IBGE', cityInfo);
                    end
        
                case 'API'
                    [cityName, cityDistance, cityInfo] = gpsLib.getCityFromAPI(refPoint, isRefPointInBrazil, IBGE);
        
                case 'IBGE'
                    cityInfo = varargin{1};
                    [cityName, cityDistance, cityInfo] = gpsLib.getCityFromIBGE(refPoint, IBGE, cityInfo);
            end
        end

        %-----------------------------------------------------------------%
        function [cityName, cityDistance, cityInfo] = getCityFromAPI(refPoint, isRefPointInBrazil, IBGE)
            arguments
                refPoint struct % struct('Latitude', {}, 'Longitude', {})
                isRefPointInBrazil (1, 1) logical
                IBGE
            end

            global locationObj
            if isempty(locationObj)
                locationObj = RF.Location();
            end

            cityName = '';
            cityDistance = -1;
            cityInfo = '';
        
            try
                cityName = Get(locationObj, refPoint, false, 'bigdatacloud', isRefPointInBrazil);
                cityInfo = struct('source', 'API');
        
                if isRefPointInBrazil
                    cityIdx = find(strcmpi(IBGE.City, cityName), 1);
                    if ~isempty(cityIdx)
                        cityDistance = deg2km(distance(refPoint.Latitude, refPoint.Longitude, IBGE.Latitude(cityIdx), IBGE.Longitude(cityIdx)));
                    end
                end
            catch
            end
        end
        
        %-----------------------------------------------------------------%
        function [cityName, cityDistance, cityInfo] = getCityFromIBGE(refPoint, IBGE, cityInfo)
            arguments
                refPoint struct % struct('Latitude', {}, 'Longitude', {})
                IBGE
                cityInfo = ''
            end

            [cityDistance, ...
             idxMin]        = min(deg2km(distance(refPoint.Latitude, refPoint.Longitude, IBGE.Latitude, IBGE.Longitude)));
            cityName        = IBGE.City{idxMin};
            cityInfo.source = 'IBGE';
        end

        %-----------------------------------------------------------------%
        function status = isRefPointInBrazil(refPoint)
            arguments
                refPoint struct % struct('Latitude', {}, 'Longitude', {})
            end

            status = ...
                refPoint.Latitude  >= RF.Location.BRAZIL_BOUNDING_BOX.lat(1) && ...
                refPoint.Latitude  <= RF.Location.BRAZIL_BOUNDING_BOX.lat(2) && ...
                refPoint.Longitude >= RF.Location.BRAZIL_BOUNDING_BOX.lng(1) && ...
                refPoint.Longitude <= RF.Location.BRAZIL_BOUNDING_BOX.lng(2);
        end

        %-----------------------------------------------------------------%
        function gpsData = interpolation(gpsArray)
            arguments
                gpsArray (:, 3) single % Status | Latitude | Longitude
            end

            gpsData = struct('Status', 0, 'Matrix', []);
            gpsStatus = max(gpsArray(:,1));
            
            if gpsStatus > 0
                gpsData.Status = gpsStatus;
        
                idxStatusInvalid = find(gpsArray(:, 1) == 0);
                if ~isempty(idxStatusInvalid)
                    idxStatusValid = find(gpsArray(:, 1) > 0);
        
                    latArray  = interp1(idxStatusValid, gpsArray(idxStatusValid,2), idxStatusInvalid, 'linear', 'extrap');
                    longArray = interp1(idxStatusValid, gpsArray(idxStatusValid,3), idxStatusInvalid, 'linear', 'extrap');
                    gpsArray(idxStatusInvalid, 2:3) = [latArray, longArray];
                end
        
                gpsData.Matrix = gpsArray(:, 2:3);
            end
        end

        %-----------------------------------------------------------------%
        function template = getTemplate()
            template = struct( ...
                'Status', 0, ...
                'Count', 0, ...
                'Latitude', -1, ...
                'Longitude', -1, ...
                'Latitude_std', -1, ...
                'Longitude_std', -1, ...
                'stdRange', -1, ...
                'Location', '', ...
                'LocationSource', '', ...
                'Matrix', [], ...
                'Edited', false ...
            );
        end

        %-----------------------------------------------------------------%
        function gpsSummary = summary(gpsData)
            arguments
                gpsData struct % struct('Status', 1, 'Matrix', [5176 x 2 single])
            end

            gpsSummary = gpsLib.getTemplate();
        
            % Organizando informação de GPS proveniente de mais de um arquivo
            % (aplicável para os arquivos MAT gerados no appAnalise, por exemplo)
            % em uma única variável.
            gpsStatus = double(arrayfun(@(x) x.Status, gpsData));
            idxStatusValid = gpsStatus ~= 0;
            gpsMatrix = double(vertcat(gpsData(idxStatusValid).Matrix));
        
            % Sumarizando a informação... essa estrutura de GPS é diferente da
            % estrutura usada na v. 1.35 do appAnalise, inserindo os campos
            % "Latitude_std", "Longitude_std" e "stdRange".
            if any(gpsStatus) && ~isempty(gpsMatrix)
                gpsSummary.Status        = max(gpsStatus);
                gpsSummary.Count         = height(gpsMatrix);
                gpsSummary.Latitude      = round(mean(gpsMatrix(:,1)),   6);
                gpsSummary.Longitude     = round(mean(gpsMatrix(:,2)),   6);
                gpsSummary.Latitude_std  = round(std(gpsMatrix(:,1), 1), 6);
                gpsSummary.Longitude_std = round(std(gpsMatrix(:,2), 1), 6);
                gpsSummary.Matrix        = gpsMatrix;
        
                stdRange = ones(1,3);
                for kk = 1:3
                    lat_min  = gpsSummary.Latitude  - kk*gpsSummary.Latitude_std;
                    lat_max  = gpsSummary.Latitude  + kk*gpsSummary.Latitude_std;
                    long_min = gpsSummary.Longitude - kk*gpsSummary.Longitude_std;
                    long_max = gpsSummary.Longitude + kk*gpsSummary.Longitude_std;
            
                    stdRange(kk) = 100 * sum(gpsMatrix(:,1) >= lat_min  & gpsMatrix(:,1) <= lat_max ...
                                           & gpsMatrix(:,2) >= long_min & gpsMatrix(:,2) <= long_max) / height(gpsMatrix);
                end

                gpsSummary.stdRange       = stdRange;
                [cityName, ~, cityInfo]   = gpsLib.findNearestCity(gpsSummary, 'API/IBGE');
                gpsSummary.Location       = cityName;

                if isstruct(cityInfo) && isfield(cityInfo, 'source')
                    gpsSummary.LocationSource = cityInfo.source;
                end
            end
        end

        %-----------------------------------------------------------------%
        function statusLabel = getGpsStatusLabel(gpsStatusCode)
            if gpsStatusCode > 0 
                statusLabel = 'Válido';
            elseif gpsStatusCode == 0
                statusLabel = '<font style="color: red;">Inválido</font>';
            else
                statusLabel = '<font style="color: red;">Definido manualmente</font>';
            end
        end

        %-----------------------------------------------------------------%
        function [monitoringType, radiusMeters] = classifyMonitoringType(gpsSummary)
            metersPerDegLat = 111000;
            metersPerDegLon = 111000 * cosd(gpsSummary.Latitude);
        
            latStdMeters = gpsSummary.Latitude_std  * metersPerDegLat;
            lonStdMeters = gpsSummary.Longitude_std * metersPerDegLon;

            radiusMeters = hypot(latStdMeters, lonStdMeters);
        
            if radiusMeters <= 30 % meters
                monitoringType = 'fixed';
            elseif radiusMeters > 300 % meters
                monitoringType = 'mobile';
            else
                monitoringType = 'undetermined';
            end
        end

        %-----------------------------------------------------------------%
        function label = lookupMunicipioIBGE(codMun)
            arguments
                codMun (1,:) char
            end
        
            persistent municipioMap
            if isempty(municipioMap)
                municipioMap = gpsLib.loadMunicipioMap();
            end
        
            label = '';
            codMun = strtrim(codMun);
            if isempty(codMun) || ~isKey(municipioMap, codMun)
                return
            end
            label = municipioMap(codMun);
        end

        %-------------------------------------------------------------------------%
        function municipioMap = loadMunicipioMap()
            municipioMap = containers.Map('KeyType', 'char', 'ValueType', 'char');
        
            matData = gpsLib.checkIfIBGEIsGlobal();
        
            tbl = matData;
            variableNames = string(tbl.Properties.VariableNames);
            if ~ismember("Code", variableNames)
                return
            end
        
            labelColumnIndex = find(variableNames ~= "Code", 1, 'first');
            if isempty(labelColumnIndex)
                return
            end
        
            codes = strtrim(string(tbl.Code));
            labels = strtrim(string(tbl{:, labelColumnIndex}));
            for ii = 1:height(tbl)
                if ismissing(codes(ii)) || codes(ii) == ""
                    continue
                end
                municipioMap(char(codes(ii))) = char(labels(ii));
            end
        end


    end
end